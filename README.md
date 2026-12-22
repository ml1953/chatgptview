# ChatGptView

chatgpt 客户端(codex 客户端)macOS 原生对话页面，支持macOS 12以上。因原生chatgpt app 目前最低支持macOS 14，该软件为替代版本。需要本机安装 Codex CLI 并登录（可以通过chatgpt官方、apikey、ccswitch等 codex cli支持的方式）。项目中不打包固定版本的 Codex。升级 CLI 后，新会话会启动本机的可执行文件。
下载ChatGptView.dmg进行安装即可。
下载地址：
https://github.com/ml1953/chatgptview/releases/tag/1.0

## 检查更新

每次启动时自动检查 GitHub 最新正式版，发现新版时弹窗提示。随时可从「ChatGptView → 检查更新…」手动检查，菜单项下方显示当前版本号。发现新版时可用浏览器下载，待任务完成后退出应用，打开 DMG，将新版拖入「应用程序」并替换旧版。

发布时先将 build.sh 中的 CFBundleShortVersionString 改为目标版本（例如 2.0），再运行 `bash build.sh --dmg`。在 ml1953/chatgptview 创建同版本号的正式 Release，上传 ChatGptView.dmg 并设为 Latest。标签支持数字点分版本和可选的 v 前缀。安装包名称不匹配时，应用提供发布页入口。

## 执行方式

- 关闭联网的只读模式和完全访问模式使用 `codex exec --json`，续聊使用同一会话 ID 的 `exec resume`。执行期间发送的消息会排队。
- 项目内自动通过双向通道执行，项目内操作自动处理，需要额外权限时弹窗询问。执行期间发送的消息会排队。
- 按需审批使用 `codex app-server` 双向通信，可在窗口中批准或拒绝请求，并在对话里回答 Codex 发来的问题或选择选项。只读且允许联网时也使用此通道，以单独指定网络权限。这两种情况均支持在任务中追加指令。
- 首个项目文件夹是工作目录和默认交付目录。用户指定其他位置时按指定位置保存。临时文件、下载依赖和缓存留在临时目录或应用数据目录。未设置项目文件夹时使用独立项目目录。只读模式无法写入成品。
- 新项目默认按需审批。已有项目保留原权限，只读项目可在输入框上方切换到按需审批。项目未指定模型或推理强度时，由 CLI 决定。应用会传入项目指令、附件路径及成品验证要求。
- 任务执行和工具选择由本机 CLI 处理。新版本的交互命令、事件类型和权限协议可能需要适配。

运行 `bash build.sh` 构建应用，运行 `bash build.sh --dmg` 构建并校验安装镜像。

任务运行中可以通过输入框下方的「权限」切换模式。当前任务保留启动时的权限，下一轮（包括已排队消息）使用最新选择。需要立即中断时，可在权限菜单中停止当前任务并取消排队。已经完成的文件操作会保留。

## 软件截图
<img width="1708" height="1296" alt="图片" src="https://github.com/user-attachments/assets/82936d59-9e8e-41b3-91d7-186e2ae9ac36" />

## 本机工具

应用会在常规搜索路径之后查找 `~/Library/Application Support/ChatGptView/Tools` 下的命令行工具，例如 `ffmpeg`。这个目录仅供本机使用，安装镜像不包含 FFmpeg。请只在其中放置可信程序。选择项目文件夹时，应用不会把文件夹中的程序自动加入搜索路径。

运行 `bash Tests/cli.sh` 可离线检查权限模式、会话恢复、消息排队和交互问题处理。
