#!/bin/bash

# Configuration
PLIST_NAME="com.local.ocr.plist"
PLIST_PATH="$HOME/Library/LaunchAgents/$PLIST_NAME"
PROJECT_DIR="$(pwd)"
EXECUTABLE_PATH="$PROJECT_DIR/.build/release/App"

# Check if swift is installed
if ! command -v swift &> /dev/null; then
    echo "Error: Swift is not installed."
    exit 1
fi

echo "Cleaning up any existing build locks and processes..."
pkill -9 -f swift &> /dev/null || true
find .build -name "lock" -exec rm -rf {} + &> /dev/null || true

echo "Building project in release mode..."
swift build -c release

if [ $? -ne 0 ]; then
    echo "Build failed."
    exit 1
fi

echo "Creating launchd plist..."
cat <<EOF > "$PLIST_NAME"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.local.ocr</string>
    <key>ProgramArguments</key>
    <array>
        <string>$EXECUTABLE_PATH</string>
        <string>serve</string>
        <string>--env</string>
        <string>production</string>
        <string>--hostname</string>
        <string>0.0.0.0</string>
        <string>--port</string>
        <string>24440</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>/tmp/com.local.ocr.out.log</string>
    <key>StandardErrorPath</key>
    <string>/tmp/com.local.ocr.err.log</string>
    <key>WorkingDirectory</key>
    <string>$PROJECT_DIR</string>
</dict>
</plist>
EOF

echo "Installing plist to $PLIST_PATH..."
cp "$PLIST_NAME" "$PLIST_PATH"

echo "Loading and starting service..."
launchctl unload "$PLIST_PATH" 2>/dev/null
launchctl load "$PLIST_PATH"

echo "Service started. Logs available at /tmp/com.local.ocr.out.log"
echo "Test with: curl -X POST -F \"image=@/path/to/image.png\" http://localhost:24440/ocr"
