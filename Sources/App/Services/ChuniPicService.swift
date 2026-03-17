import Vapor
import Vision
import CoreImage
import CoreGraphics
#if canImport(UIKit)
import UIKit
#endif

struct ChuniMusic: Content {
    let musicId: Int
    let name: String
    let sortName: String
    let artistName: String
    let genre: String
    let releaseVersion: String
    let levels: [String: LevelInfo]

    struct LevelInfo: Content {
        let enable: Bool
        let level: Int
        let levelDecimal: Int
        let diff: Int
    }
}

struct ChuniPicService {
    let ocrService: OCRService
    // Reuse context for performance
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    init(ocrService: OCRService) {
        self.ocrService = ocrService
    }

    private struct OCRLine {
        let index: Int
        let raw: String
        let normalized: String
        let confusable: String
    }

    private struct SongSearchKey {
        let song: ChuniMusic
        let titleVariants: [String]
        let artistNormalized: String
        let artistConfusable: String
        let shortGenericTitle: Bool
    }

    private struct MatchCandidate {
        let song: ChuniMusic
        let score: Double
        let titleDistance: Double
        let artistDistance: Double?
        let source: String
    }
    
    func loadMusicData(path: String) throws -> [ChuniMusic] {
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([ChuniMusic].self, from: data)
    }
    
    func analyzeImage(data: Data, musicList: [ChuniMusic]) async throws -> (ocrText: String, song: ChuniMusic?, score: Int?, difficulty: String?, ratingStr: String?) {
        let text = try await processImage(data: data)
        let splitLines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)

        var ocrLines: [OCRLine] = []
        for (index, rawValue) in splitLines.enumerated() {
            let trimmed = String(rawValue).trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            ocrLines.append(
                OCRLine(
                    index: index,
                    raw: trimmed,
                    normalized: normalizeForMatch(trimmed),
                    confusable: normalizeConfusable(trimmed)
                )
            )
        }

        if ocrLines.isEmpty {
            return (text, nil, nil, nil, nil)
        }

        var usedIndices = Set<Int>()

        // 1) Find Score and disable its line.
        var score: Int? = nil
        if let scoreRegex = try? NSRegularExpression(pattern: "\\b\\d{1,3}(?:[,.\\s]\\d{3})+\\b") {
            var scoreCandidates: [(index: Int, value: Int, priority: Int)] = []
            for line in ocrLines {
                let nsRange = NSRange(line.raw.startIndex..., in: line.raw)
                let matches = scoreRegex.matches(in: line.raw, range: nsRange)
                for match in matches {
                    guard let range = Range(match.range, in: line.raw) else { continue }
                    let parsed = String(line.raw[range]).replacingOccurrences(of: "\\D", with: "", options: .regularExpression)
                    guard let value = Int(parsed), value <= 1_010_000 else { continue }
                    let priority = lineHasScoreHint(line.raw) ? 2 : 1
                    scoreCandidates.append((line.index, value, priority))
                }
            }

            if let selected = scoreCandidates.sorted(by: {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                if $0.value != $1.value { return $0.value > $1.value }
                return $0.index < $1.index
            }).first {
                score = selected.value
                usedIndices.insert(selected.index)
            }
        }

        // 2) Find Difficulty and disable its line.
        var difficulty: String? = nil
        for line in ocrLines where !usedIndices.contains(line.index) {
            if let parsed = parseDifficultyId(from: line.raw) {
                difficulty = parsed
                usedIndices.insert(line.index)
                break
            }
        }

        // Build searchable lines: remove score/difficulty lines and obvious UI-noise lines.
        let lineByIndex = Dictionary(uniqueKeysWithValues: ocrLines.map { ($0.index, $0) })
        let candidateLines = ocrLines.filter {
            !usedIndices.contains($0.index) && !isUiNoiseLine($0.raw)
        }
        let hasCJKLongLine = candidateLines.contains {
            containsCJK($0.raw) && $0.normalized.replacingOccurrences(of: " ", with: "").count >= 6
        }

        let searchKeys = musicList.map { makeSearchKey(song: $0) }
        var candidates: [MatchCandidate] = []

        // 3) Pair-first matching from bottom to top.
        if candidateLines.count >= 2 {
            for artistPos in stride(from: candidateLines.count - 1, through: 1, by: -1) {
                let artistLine = candidateLines[artistPos]
                let titleLine = candidateLines[artistPos - 1]
                let gap = artistLine.index - titleLine.index

                var pairBonus = 0.0
                if gap == 1 {
                    pairBonus = 0.07
                } else if gap == 2,
                          let middle = lineByIndex[titleLine.index + 1],
                          isUiNoiseLine(middle.raw) {
                    pairBonus = 0.03
                } else {
                    continue
                }

                let bottomBonus = bottomPositionBonus(index: artistLine.index, total: ocrLines.count)

                for key in searchKeys {
                    let titleDistance = bestTitleDistance(input: titleLine.normalized, variants: key.titleVariants)
                    if titleDistance > 0.45 { continue }

                    let artistRaw = normalizedDistance(artistLine.normalized, key.artistNormalized)
                    let artistConf = normalizedDistance(artistLine.confusable, key.artistConfusable)
                    let artistDistance = min(artistRaw, artistConf + 0.04)

                    var composite = 0.65 * titleDistance + 0.35 * artistDistance
                    composite -= pairBonus
                    composite -= bottomBonus

                    if key.shortGenericTitle && artistDistance > 0.33 {
                        composite += 0.20
                    }
                    if titleDistance < 0.20 && artistDistance < 0.30 {
                        composite -= 0.06
                    }
                    if hasScrollFragmentBonus(input: titleLine.normalized, variants: key.titleVariants) {
                        composite -= 0.08
                    }
                    if key.shortGenericTitle && titleDistance < 0.04 {
                        // Keep recall for short-but-exact titles such as BIRTH.
                        composite -= 0.04
                    }

                    candidates.append(
                        MatchCandidate(
                            song: key.song,
                            score: composite,
                            titleDistance: titleDistance,
                            artistDistance: artistDistance,
                            source: "pair"
                        )
                    )
                }
            }
        }

        // 4) Artist-anchor wrap matching for scrolling titles (tail above + head below around artist).
        if candidateLines.count >= 3 {
            for anchorPos in 1..<(candidateLines.count - 1) {
                let anchorLine = candidateLines[anchorPos]
                let bottomBonus = bottomPositionBonus(index: anchorLine.index, total: ocrLines.count)

                for key in searchKeys {
                    let artistRaw = normalizedDistance(anchorLine.normalized, key.artistNormalized)
                    let artistConf = normalizedDistance(anchorLine.confusable, key.artistConfusable)
                    let artistDistance = min(artistRaw, artistConf + 0.04)
                    if artistDistance > 0.40 { continue }

                    guard let wrapped = bestWrappedTitleDistance(key: key, lines: candidateLines, anchorPos: anchorPos),
                          wrapped.distance <= 0.40 else {
                        continue
                    }

                    var composite = 0.58 * wrapped.distance + 0.42 * artistDistance
                    composite -= (0.08 + bottomBonus + wrapped.evidenceBonus)

                    if key.shortGenericTitle {
                        composite += 0.14
                    }

                    candidates.append(
                        MatchCandidate(
                            song: key.song,
                            score: composite,
                            titleDistance: wrapped.distance,
                            artistDistance: artistDistance,
                            source: "wrap"
                        )
                    )
                }
            }
        }

        // 5) Guarded single-line fallback (still bottom-first).
        for line in candidateLines.reversed() {
            let bottomBonus = bottomPositionBonus(index: line.index, total: ocrLines.count)
            let compactInput = line.normalized.replacingOccurrences(of: " ", with: "")
            let shortASCIIToken = isShortASCIIAlphaNumericToken(compactInput)

            for key in searchKeys {
                let titleDistance = bestTitleDistance(input: line.normalized, variants: key.titleVariants)
                if titleDistance > 0.28 { continue }

                var composite = titleDistance - (bottomBonus * 0.6)
                var bestArtistSupport: Double? = nil

                if shortASCIIToken {
                    let hasNearLengthVariant = key.titleVariants.contains {
                        abs($0.replacingOccurrences(of: " ", with: "").count - compactInput.count) <= 1
                    }
                    if !hasNearLengthVariant {
                        let support = bestArtistSupportDistance(
                            for: key,
                            in: candidateLines,
                            excluding: line.index
                        )
                        bestArtistSupport = support
                        if support > 0.40 {
                            continue
                        }
                    }
                }

                if key.shortGenericTitle {
                    let support = bestArtistSupport ?? bestArtistSupportDistance(
                        for: key,
                        in: candidateLines,
                        excluding: line.index
                    )
                    bestArtistSupport = support

                    if support <= 0.30 {
                        composite += 0.03
                    } else if titleDistance <= 0.05 {
                        // High recall preference for exact short titles when artist OCR is noisy.
                        composite += 0.10
                    } else {
                        // Suppress generic short-title steals (e.g. Flower vs long scrolling title).
                        composite += 0.24
                    }

                    if support > 0.45 && titleDistance > 0.02 {
                        continue
                    }

                    if hasCJKLongLine,
                       !containsCJK(line.raw),
                       support > 0.45,
                       titleDistance <= 0.05 {
                        continue
                    }
                }

                if hasScrollFragmentBonus(input: line.normalized, variants: key.titleVariants) {
                    composite -= 0.05
                }

                candidates.append(
                    MatchCandidate(
                        song: key.song,
                        score: composite,
                        titleDistance: titleDistance,
                        artistDistance: bestArtistSupport,
                        source: key.shortGenericTitle ? "single-short" : "single"
                    )
                )
            }
        }

        // 6) Candidate selection with threshold and margin guard.
        var bestMatch: ChuniMusic? = nil
        if !candidates.isEmpty {
            let sorted = candidates.sorted {
                if $0.score != $1.score { return $0.score < $1.score }
                return $0.titleDistance < $1.titleDistance
            }

            let top = sorted[0]
            let second = sorted.count > 1 ? sorted[1] : nil
            var accept = top.score < 0.36

            if let second {
                let margin = second.score - top.score
                if top.score > 0.10 && margin < 0.015 {
                    accept = false
                }
                if top.source == "single-short" && margin < 0.04 && top.titleDistance > 0.03 {
                    accept = false
                }
            }

            if top.source == "single-short",
               let artistDistance = top.artistDistance,
               artistDistance > 0.60,
               top.titleDistance > 0.01 {
                accept = false
            }

            if accept {
                bestMatch = top.song
            }
        }

        // 7) Calculate Rating if possible.
        var ratingStr: String? = nil
        if let s = score, let m = bestMatch,
           let diff = difficulty,
           let levelInfo = m.levels[diff],
           levelInfo.enable {
            ratingStr = calculateRating(score: s, level: levelInfo.level, levelDecimal: levelInfo.levelDecimal)
        }

        return (text, bestMatch, score, difficulty, ratingStr)
    }

    private func makeSearchKey(song: ChuniMusic) -> SongSearchKey {
        var variants = Set<String>()

        let normalizedName = normalizeForMatch(song.name)
        if !normalizedName.isEmpty {
            variants.insert(normalizedName)
            let noBrackets = normalizeForMatch(stripBracketChars(song.name))
            if !noBrackets.isEmpty {
                variants.insert(noBrackets)
            }
        }

        let normalizedSortName = normalizeForMatch(song.sortName)
        if !normalizedSortName.isEmpty {
            variants.insert(normalizedSortName)
            let strippedSort = normalizeForMatch(removeParentheticalSuffix(song.sortName))
            if !strippedSort.isEmpty {
                variants.insert(strippedSort)
            }
        }

        return SongSearchKey(
            song: song,
            titleVariants: Array(variants),
            artistNormalized: normalizeForMatch(song.artistName),
            artistConfusable: normalizeConfusable(song.artistName),
            shortGenericTitle: isShortGenericTitle(song.name)
        )
    }

    private func parseDifficultyId(from line: String) -> String? {
        let value = line.uppercased()
        if value.contains("ULTIMA") { return "4" }
        if value.contains("MASTER") { return "3" }
        if value.contains("EXPERT") { return "2" }
        if value.contains("ADVANCED") { return "1" }
        if value.contains("BASIC") { return "0" }
        return nil
    }

    private func lineHasScoreHint(_ line: String) -> Bool {
        let upper = line.uppercased()
        return upper.contains("SCORE") || line.contains("分数") || line.contains("攻")
    }

    private func isUiNoiseLine(_ line: String) -> Bool {
        if lineHasScoreHint(line) || parseDifficultyId(from: line) != nil {
            return true
        }

        let upper = line.uppercased()
        let keywords = [
            "TRACK", "MIRROR", "LEVEL", "SPEED", "ATTACK", "JUSTICE", "CRITICAL",
            "SETTING", "OFF", "ON", "等級", "等级", "音符速度", "镜像", "鏡像", "設定"
        ]
        if keywords.contains(where: { upper.contains($0) || line.contains($0) }) {
            return true
        }

        let stripped = line.replacingOccurrences(of: " ", with: "")
        if stripped.range(of: "^[0-9,.:+*\\-]+$", options: .regularExpression) != nil {
            return true
        }

        if stripped.count <= 2,
           stripped.rangeOfCharacter(from: CharacterSet.letters) == nil {
            return true
        }

        return false
    }

    private func normalizeForMatch(_ value: String) -> String {
        let folded = value
            .folding(options: [.diacriticInsensitive, .widthInsensitive, .caseInsensitive], locale: .current)
            .lowercased()

        var scalars: [UnicodeScalar] = []
        scalars.reserveCapacity(folded.unicodeScalars.count)

        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || scalar.properties.isIdeographic || scalar.properties.isAlphabetic {
                scalars.append(scalar)
            } else if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                scalars.append(" ")
            } else {
                scalars.append(" ")
            }
        }

        return collapseWhitespace(String(String.UnicodeScalarView(scalars)))
    }

    private func normalizeConfusable(_ value: String) -> String {
        let normalized = normalizeForMatch(value)
        return String(normalized.map { char in
            switch char {
            case "1", "|", "!", "i", "l", "I":
                return "l"
            case "0", "o", "O":
                return "o"
            default:
                return char
            }
        })
    }

    private func collapseWhitespace(_ value: String) -> String {
        value
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stripBracketChars(_ value: String) -> String {
        let bracketChars = CharacterSet(charactersIn: "[]{}()【】（）「」『』＜＞<>")
        let filtered = value.unicodeScalars.filter { !bracketChars.contains($0) }
        return String(String.UnicodeScalarView(filtered))
    }

    private func removeParentheticalSuffix(_ value: String) -> String {
        if let idx = value.firstIndex(of: "(") {
            return String(value[..<idx])
        }
        if let idx = value.firstIndex(of: "（") {
            return String(value[..<idx])
        }
        return value
    }

    private func isShortGenericTitle(_ title: String) -> Bool {
        let normalized = normalizeForMatch(title).replacingOccurrences(of: " ", with: "")
        if normalized.isEmpty || normalized.count > 8 {
            return false
        }
        return normalized.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
    }

    private func isShortASCIIAlphaNumericToken(_ value: String) -> Bool {
        if value.isEmpty || value.count > 6 {
            return false
        }
        return value.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII
        }
    }

    private func containsCJK(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            scalar.properties.isIdeographic || scalar.value >= 0x3040 && scalar.value <= 0x30FF
        }
    }

    private func normalizedDistance(_ lhs: String, _ rhs: String) -> Double {
        if lhs.isEmpty || rhs.isEmpty {
            return 1.0
        }
        let denominator = Double(max(lhs.count, rhs.count))
        if denominator == 0 {
            return 1.0
        }
        return Double(levenshtein(lhs, rhs)) / denominator
    }

    private func bestTitleDistance(input: String, variants: [String]) -> Double {
        if input.isEmpty {
            return 1.0
        }

        var best = 1.0
        for variant in variants where !variant.isEmpty {
            var distance = normalizedDistance(input, variant)
            if variant.contains(input) && input.count >= 4 {
                distance = max(0.0, distance - 0.12)
            } else if input.contains(variant) && variant.count >= 4 {
                distance = max(0.0, distance - 0.08)
            }
            best = min(best, distance)
        }
        return best
    }

    private func hasScrollFragmentBonus(input: String, variants: [String]) -> Bool {
        if input.count < 5 {
            return false
        }
        for variant in variants {
            if variant.count >= input.count + 3 && variant.contains(input) {
                return true
            }
            if input.count >= 6 {
                let suffixLength = min(8, input.count)
                let suffix = String(input.suffix(suffixLength))
                if variant.contains(suffix) {
                    return true
                }
            }
        }
        return false
    }

    private func compactNormalized(_ value: String) -> String {
        value.replacingOccurrences(of: " ", with: "")
    }

    private func bestWrappedTitleDistance(key: SongSearchKey, lines: [OCRLine], anchorPos: Int) -> (distance: Double, evidenceBonus: Double)? {
        guard anchorPos > 0, anchorPos < lines.count - 1 else {
            return nil
        }

        let upper = lines[anchorPos - 1]
        let lower = lines[anchorPos + 1]

        let upperCompact = compactNormalized(upper.normalized)
        let lowerCompact = compactNormalized(lower.normalized)
        if upperCompact.isEmpty || lowerCompact.isEmpty {
            return nil
        }

        let belowThenAbove = collapseWhitespace(lower.normalized + " " + upper.normalized)
        let aboveThenBelow = collapseWhitespace(upper.normalized + " " + lower.normalized)

        var bestDistance = bestTitleDistance(input: belowThenAbove, variants: key.titleVariants)
        bestDistance = min(bestDistance, bestTitleDistance(input: aboveThenBelow, variants: key.titleVariants))
        bestDistance = min(bestDistance, bestTitleDistance(input: lower.normalized, variants: key.titleVariants))
        bestDistance = min(bestDistance, bestTitleDistance(input: upper.normalized, variants: key.titleVariants))

        var evidenceBonus = 0.0
        if hasHeadTailEvidence(head: lowerCompact, tail: upperCompact, variants: key.titleVariants) {
            evidenceBonus += 0.10
        }
        if hasHeadTailEvidence(head: upperCompact, tail: lowerCompact, variants: key.titleVariants) {
            evidenceBonus += 0.06
        }

        if containsCJK(lower.raw) && isShortASCIIAlphaNumericToken(upperCompact) {
            evidenceBonus += 0.04
        }
        if containsCJK(upper.raw) && isShortASCIIAlphaNumericToken(lowerCompact) {
            evidenceBonus += 0.02
        }

        if evidenceBonus == 0.0 && bestDistance > 0.30 {
            return nil
        }

        return (bestDistance, evidenceBonus)
    }

    private func hasHeadTailEvidence(head: String, tail: String, variants: [String]) -> Bool {
        if head.count < 4 || tail.count < 4 {
            return false
        }

        for variant in variants {
            let compactVariant = compactNormalized(variant)
            if compactVariant.isEmpty {
                continue
            }

            guard let headRange = compactVariant.range(of: head),
                  let tailRange = compactVariant.range(of: tail) else {
                continue
            }

            let headStart = compactVariant.distance(from: compactVariant.startIndex, to: headRange.lowerBound)
            let tailStart = compactVariant.distance(from: compactVariant.startIndex, to: tailRange.lowerBound)
            let quarter = max(2, compactVariant.count / 4)

            let nearPrefix = headStart <= quarter
            let nearSuffix = tailStart >= max(0, compactVariant.count - tail.count - quarter)
            if nearPrefix && nearSuffix {
                return true
            }
        }

        return false
    }

    private func bestArtistSupportDistance(for key: SongSearchKey, in lines: [OCRLine], excluding index: Int) -> Double {
        var best = 1.0
        for line in lines where line.index != index {
            let raw = normalizedDistance(line.normalized, key.artistNormalized)
            let conf = normalizedDistance(line.confusable, key.artistConfusable)
            best = min(best, min(raw, conf + 0.04))
        }
        return best
    }

    private func bottomPositionBonus(index: Int, total: Int) -> Double {
        if total <= 1 {
            return 0.0
        }
        let ratio = Double(index) / Double(max(total - 1, 1))
        return ratio * 0.04
    }
    
    // Rating Calculation Logic
    private func calculateRating(score: Int, level: Int, levelDecimal: Int) -> String {
        let ds = Double(levelDecimal) + Double(level) * 100.0 // e.g. 50 + 15*100 = 1550
        
        var rating: Double = 0
        let s = Double(score)
        
        if s < 975000 {
            rating = 0
        } else if s < 1000000 {
            rating = floor((s - 975000) / 250) + ds
        } else if s < 1005000 {
            rating = floor((s - 1000000) / 100) + 100 + ds
        } else if s < 1007500 {
            rating = floor((s - 1005000) / 50) + 150 + ds
        } else if s < 1009000 {
            rating = floor((s - 1007500) / 100) + 200 + ds
        } else {
            rating = ds + 215
        }
        
        // Format to string (e.g. 1765 -> 17.65)
        let ratingInt = Int(rating)
        var ratingStr = String(ratingInt)
        
        if ratingInt != 0 {
            if ratingStr.count == 1 {
                ratingStr = "0.0" + ratingStr
            } else if ratingStr.count == 2 {
                ratingStr = "0." + ratingStr
            } else {
               ratingStr = String(ratingStr.dropLast(2)) + "." + String(ratingStr.suffix(2))
            }
        } else {
            return "0.00"
        }
        return ratingStr
    }
    
    // Levenshtein implementation
    private func levenshtein(_ s1: String, _ s2: String) -> Int {
        let s1 = Array(s1)
        let s2 = Array(s2)
        let (n, m) = (s1.count, s2.count)
        
        if n == 0 { return m }
        if m == 0 { return n }

        // Use array (row) optimization
        var prev = Array(0...m)
        var curr = [Int](repeating: 0, count: m + 1)

        for i in 1...n {
            curr[0] = i
            for j in 1...m {
                if s1[i-1] == s2[j-1] {
                     curr[j] = prev[j-1]
                } else {
                     curr[j] = min(prev[j-1], prev[j], curr[j-1]) + 1
                }
            }
            prev = curr
        }
        return prev[m]
    }

    func processImage(data: Data) async throws -> String {
        guard let ciImage = CIImage(data: data) else {
            throw Abort(.badRequest, reason: "Invalid image data")
        }

        if let warpedImage = detectAndWarpScreen(image: ciImage) {
            let warpedText = try await recognizeInRoi(image: warpedImage)
            if isUsableOCRText(warpedText) {
                return warpedText
            }
        }

        // Fallback path: when warp is unavailable or produces low-signal OCR.
        return try await recognizeInRoi(image: ciImage)
    }

    private func recognizeInRoi(image: CIImage) async throws -> String {
        let extent = image.extent
        let outputRect = CGRect(
            x: extent.origin.x + (extent.width * 0.50),
            y: extent.origin.y + (extent.height * 0.70), // Top 30%
            width: extent.width * 0.47,
            height: extent.height * 0.30
        )
        let roiImage = image.cropped(to: outputRect)
        
        // 2.5. Remove Top/Right Black Border from ROI
        // Logic disabled
        // let cleanedRoiImage = removeTopBlackBorder(image: roiImage)
        
        var finalImage = roiImage
        if finalImage.extent.height < 28 && finalImage.extent.height > 0 {
            let scale = 28.0 / finalImage.extent.height
            finalImage = finalImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        }

        // 4. Mask below longest center line (Replaces mask_below_longest_center_line)
        // Requires rendering to bitmap to analyze pixels
        guard let cgImage = context.createCGImage(finalImage, from: finalImage.extent) else {
            throw Abort(.internalServerError, reason: "Failed to render processing result")
        }
        
        let maskedCGImage = try maskBelowLongestCenterLine(image: cgImage)

        // 5. Convert to Data for OCR (JPEG)
        let finalCIImage = CIImage(cgImage: maskedCGImage)
        // Use JPEG for stability, higher compression but good enough for OCR usually
        guard let outputData = context.jpegRepresentation(of: finalCIImage, colorSpace: finalCIImage.colorSpace ?? CGColorSpaceCreateDeviceRGB(), options: [:]) else {
            throw Abort(.internalServerError, reason: "Failed to encode final image")
        }

        // 6. Recognize Text
        return try await ocrService.recognizeText(from: outputData, languages: ["ja-JP", "en"])
    }

    private func isUsableOCRText(_ text: String) -> Bool {
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let compactCount = text
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .count

        let upperText = text.uppercased()
        let hasStrongHint = lines.contains(where: { lineHasScoreHint($0) || parseDifficultyId(from: $0) != nil })
            || upperText.contains("TRACK")
            || upperText.contains("MASTER")

        if hasStrongHint {
            return true
        }

        if lines.count >= 5 {
            return true
        }

        if compactCount >= 14 && lines.count >= 2 {
            return true
        }

        return false
    }

    private func detectAndWarpScreen(image: CIImage) -> CIImage? {
        let handler = VNImageRequestHandler(ciImage: image, options: [:])

        // Two-pass detection: keep precision first, then retry with looser constraints.
        let detectionProfiles: [(Float, Float, Float, Float, Float)] = [
            (0.80, 0.30, 3.0, 0.20, 30),
            (0.55, 0.20, 4.0, 0.15, 45)
        ]

        for profile in detectionProfiles {
            let request = VNDetectRectanglesRequest()
            request.minimumConfidence = profile.0
            request.minimumAspectRatio = profile.1
            request.maximumAspectRatio = profile.2
            request.minimumSize = profile.3
            request.quadratureTolerance = profile.4
            request.maximumObservations = 8

            guard let _ = try? handler.perform([request]),
                  let results = request.results,
                  !results.isEmpty,
                  let best = bestRectangle(from: results) else {
                continue
            }

            if let warped = warp(image: image, rectangle: best) {
                return warped
            }
        }

        return nil
    }

    private func bestRectangle(from results: [VNRectangleObservation]) -> VNRectangleObservation? {
        let preferred = results.filter { isLikelyScreen($0) }
        let pool = preferred.isEmpty ? results : preferred

        return pool.max { lhs, rhs in
            let lhsScore = CGFloat(lhs.confidence) * lhs.boundingBox.width * lhs.boundingBox.height
            let rhsScore = CGFloat(rhs.confidence) * rhs.boundingBox.width * rhs.boundingBox.height
            return lhsScore < rhsScore
        }
    }

    private func isLikelyScreen(_ rectangle: VNRectangleObservation) -> Bool {
        let box = rectangle.boundingBox
        let area = box.width * box.height
        if area < 0.35 {
            return false
        }

        let centerX = box.midX
        let centerY = box.midY
        if abs(centerX - 0.5) > 0.30 || abs(centerY - 0.5) > 0.30 {
            return false
        }

        return true
    }

    private func warp(image: CIImage, rectangle: VNRectangleObservation) -> CIImage? {
        let w = image.extent.width
        let h = image.extent.height

        let tl = CIVector(x: rectangle.topLeft.x * w, y: rectangle.topLeft.y * h)
        let tr = CIVector(x: rectangle.topRight.x * w, y: rectangle.topRight.y * h)
        let bl = CIVector(x: rectangle.bottomLeft.x * w, y: rectangle.bottomLeft.y * h)
        let br = CIVector(x: rectangle.bottomRight.x * w, y: rectangle.bottomRight.y * h)

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else {
            return nil
        }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(tl, forKey: "inputTopLeft")
        filter.setValue(tr, forKey: "inputTopRight")
        filter.setValue(bl, forKey: "inputBottomLeft")
        filter.setValue(br, forKey: "inputBottomRight")
        return filter.outputImage
    }

    private func removeTopBlackBorder(image: CIImage) -> CIImage {
        let context = self.context
        guard let cgImage = context.createCGImage(image, from: image.extent) else { return image }
        
        // Analyze buffer
        let width = cgImage.width
        let height = cgImage.height
        let colorSpace = CGColorSpaceCreateDeviceGray()
        var buffer = [UInt8](repeating: 0, count: width * height)
        
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return image }
        
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        
        // Find consecutive rows from TOP that are >70% black (<90 luminance)
        // Assumption: Buffer matches LLO coordinate system (Row 0 is Bottom).
        // Scan from Top (y = height - 1) down.
        var rowsToRemove = 0
        
        // Iterate downwards from Top (Height-1)
        for y in (0..<height).reversed() {
            var blackCount = 0
            let rowOffset = y * width
            for x in 0..<width {
                // Check if pixel is dark (< 90)
                if buffer[rowOffset + x] < 90 {
                    blackCount += 1
                }
            }
            
            let blackRatio = Double(blackCount) / Double(width)
            if blackRatio > 0.7 {
                rowsToRemove += 1
            } else {
                // Stop at first non-black row
                break
            }
        }
        
        if rowsToRemove > 0 && rowsToRemove < height {
            // Remove 'rowsToRemove' from Top.
            // CoreImage: (0,0) is bottom-left.
            // Keeping the bottom part means reducing height.
            let newRect = CGRect(
                x: image.extent.origin.x,
                y: image.extent.origin.y, 
                width: image.extent.width,
                height: image.extent.height - CGFloat(rowsToRemove)
            )
            return image.cropped(to: newRect)
        }
        
        return image
    }

    private func maskBelowLongestCenterLine(image: CGImage) throws -> CGImage {
        let width = image.width
        let height = image.height
        let colorSpace = CGColorSpaceCreateDeviceGray()
        
        // Allocate buffer for 8-bit grayscale
        var buffer = [UInt8](repeating: 0, count: width * height)
        
        // Create context pointing to our buffer
        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return image
        }

        // Draw image to buffer (converts to grayscale)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        
        // Analyze buffer
        // Python logic was: Scan Bottom Half (0.5 to 0.95 from Top).
        // In LLO Coordinates (0=Bottom), this corresponds to scanning 0.05 to 0.50 from Bottom.
        
        let yStart = Int(Double(height) * 0.05)
        let yEnd = Int(Double(height) * 0.50)
        
        var maxLen = 0
        var maxRowIndex = -1
        
        // Scan upwards from Bottom (0.05) to Middle (0.50)
        for y in yStart..<yEnd {
            var blackCount = 0
            let rowOffset = y * width
            for x in 0..<width {
                // < 150 assumes black/dark pixel
                if buffer[rowOffset + x] < 150 {
                    blackCount += 1
                }
            }
            if blackCount > maxLen {
                maxLen = blackCount
                maxRowIndex = y
            }
        }
        
        // Mask: Set everything BELOW (visual bottom) maxRowIndex - 15 to black.
        // In LLO, "below" means index < maxRowIndex.
        // Python logic: max_row (from top) + 15 -> masked out below it.
        // LLO equivalent: maxRow (from bottom) - 15 -> masked out below it (indices < threshold).
        if maxRowIndex != -1 && maxLen > 0 {
            let maskThresholdY = maxRowIndex - 15
            // Mask everything below maskThresholdY (i.e., 0 to maskThresholdY)
            if maskThresholdY > 0 {
                let bytesToZero = maskThresholdY * width
                if bytesToZero < buffer.count {
                    for i in 0..<bytesToZero {
                         buffer[i] = 0 
                    }
                }
            }
        }
        
        // Create new image from modified context
        guard let newImage = context.makeImage() else {
            return image
        }
        return newImage
    }
}
