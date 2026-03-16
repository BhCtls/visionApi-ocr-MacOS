# Vision API (Local OCR Service)

A lightweight, local OCR API service using Apple's Vision framework and Vapor.

## Installation

1. Ensure Xcode Command Line Tools are installed:
   ```bash
   xcode-select --install
   ```

2. Run the deployment script:
   ```bash
   ./deploy.sh
   ```
   This will:
   - Build the project in release mode.
   - Install a `launchd` service (`com.local.ocr`) to keep it running in the background.
   - Start the service on port 8080.

## Usage

Send a POST request to `/ocr` with an image file.

### Example (cURL)

```bash
curl -X POST -F "image=@/path/to/scan.png" http://localhost:24440/ocr
```

### Response

The API returns the raw recognized text as `text/plain` string.

## Logs

- Service output: `/tmp/com.local.ocr.out.log`
- Service errors: `/tmp/com.local.ocr.err.log`
- Deployment log: `deploy.log` (in project root)

## Manual run

To run manually for debugging:
```bash
swift run
```

# 基于 Swift 和 Vapor 的本地 OCR API 服务已搭建完成。

## 实现概览
### 核心 OCR 服务 (OCRService.swift):

直接调用 Apple 原生 Vision 框架 (VNRecognizeTextRequest)。
使用 accurate 模式识别，支持中英文 (zh-Hans, en-US)。
通过 Task.detached 在非主线程运行，保证 API 高并发下的响应速度。
API 接口 (OCRController.swift):

## 提供 POST /ocr 接口。
支持 multipart/form-data (推荐，通用性强) 和 Run binary body (适合脚本透传)。
直接返回纯文本字符串内容。
自动化部署 (deploy.sh):

## 自动编译 Release 版本 (性能最优)。
创建并加载 launchd 配置文件 (com.local.ocr.plist)，实现开机自启和后台常驻。
当前状态
项目初始化已完成，依赖库正在后台编译中 (Vapor 首次编译需要拉取大量依赖，可能需要几分钟)。

您可以查看编译进度：

## 使用方法
待编译完成且服务自动启动后 (默认端口 8080)，您可以使用以下命令测试：

命令行 (cURL):

Python 脚本示例:

## 管理服务
重启/停止: 使用 launchctl 命令
查看日志:
标准输出: cat /tmp/com.local.ocr.out.log
错误日志: cat /tmp/com.local.ocr.err.log
如果需要对外网提供服务 (不仅仅是本机访问)，请修改 deploy.sh 中的 --hostname 127.0.0.1 为 --hostname 0.0.0.0，然后重新运行 deploy.sh。

