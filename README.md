<div align="center">

# ChatGptView

**在 macOS 12 上就能跑的原生 ChatGPT / Codex 客户端**

[下载最新版](https://github.com/ml1953/chatgptview/releases/latest) · [安装说明](#安装) · [常见问题](#常见问题)

</div>

<img width="1708" height="1296" alt="ChatGptView 主界面" src="https://github.com/user-attachments/assets/82936d59-9e8e-41b3-91d7-186e2ae9ac36" />

## 为什么做这个

OpenAI 官方的 ChatGPT 桌面版要求 **macOS 14 及以上**。很多 Mac 升不上去——2017 到 2019 款的机器、公司统一配发的电脑、以及不想为了一个聊天软件重装系统的人，都被挡在门外，只能用浏览器。

ChatGptView 是一个原生 Swift 写的 macOS 窗口，把本机已经装好的 Codex CLI 包成可以每天用的对话界面。**macOS 12 就能跑，安装包 约 2.1 MB。**

它不是官方客户端的皮肤，也不代理任何流量。它只是替你调用你自己的 Codex CLI，登录信息、额度、模型都还是你自己的。

## 它能做什么

- **原生窗口**，macOS 12 及以上，Swift 编写，没有 Electron，安装包 约 2.1 MB
- **复用本机 Codex CLI 的登录**——ChatGPT OAuth 或 API Key 都行，应用不打包 CLI，升级 CLI 后自动用新版
- **让 Codex 直接改你本机的文件**——这是浏览器版做不到的
- **多项目、多对话**，侧边栏切换，对话内搜索
- **四种权限**：只读 / 项目内自动 / 按需审批 / 完全访问
- **在窗口里回答 Codex 的提问**——多选题、确认框、权限申请都能直接点
- **附件**（文件、图片）、模型与推理强度选择
- **边跑边聊**——任务执行中继续发消息，默认补充到当前任务，也可以选择排队到下一轮
- **会话恢复**——关掉再开，接着上次的对话继续
- **自动检查更新**，从 GitHub Releases 拉新版

## 安装

### 第一步：装好 Codex CLI 并登录

ChatGptView 依赖本机的 Codex CLI，需要先准备好：

```bash
npm install -g @openai/codex
codex login
```

用 API Key 的话，在 ChatGptView 的「切换登录方式」里选「使用 API Key」即可，密钥由 CLI 保存，应用不碰。

### 第二步：下载安装

从 [Releases](https://github.com/ml1953/chatgptview/releases/latest) 下载 `ChatGptView.dmg`，打开后把左侧图标拖进「应用程序」。

### 第三步：首次打开

应用目前没有 Apple 开发者签名，macOS 会拦一次。任选一种：

**方法一（推荐）**：在「应用程序」里找到 ChatGptView，**右键 → 打开**，在弹窗里再点一次「打开」。

**方法二**：终端执行

```bash
xattr -dr com.apple.quarantine /Applications/ChatGptView.app
```

只需做一次，之后正常双击打开。

## 怎么用

1. 打开应用，选一个**项目文件夹**作为工作目录（不选也可以，会用一个独立目录）
2. 在输入框上方选**权限模式**
3. 输入任务，回车发送

想让 Codex 真的生成或修改文件，权限至少要选「项目内自动」或「按需审批」。**只读模式下写不了文件**，这是设计如此。

## 权限模式

| 模式 | 行为 |
|---|---|
| **只读** | 只能读文件、回答问题，不能写入 |
| **项目内自动** | 在项目文件夹内自动读写，超出范围时询问 |
| **按需审批** | 允许在项目内写入，Codex 请求额外权限时在对话中询问 |
| **完全访问** | 不再询问，Codex 可自动执行命令、改项目外文件、联网，任务中可继续补充消息 |

权限是**按项目保存**的。任务运行中可以随时切换，但**当前任务保留启动时的权限**，新设置从下一轮开始生效（包括已经排队的消息）。需要立刻停下时，在权限菜单里选「停止当前任务并取消排队」——已经完成的文件操作会保留。

## 归档与审批

- 右键对话选择「归档对话」。展开「已归档」即可查看，搜索也会标出归档结果。点击「恢复到最近」或发送新消息即可恢复。正在运行的对话需要先完成或停止。
- 侧边栏出现「待审批」时，点击对应项目进入对话。核对命令、目录和权限范围后，选择「拒绝」「允许一次」或「允许本轮」。切换项目不会自动批准请求。

## 常见问题

**支持 Apple Silicon（M1/M2/M3/M4）吗？**
目前发布的是 x86_64 构建，在 Apple Silicon 上通过 Rosetta 2 运行，功能正常，但不是原生 arm64。

**需要梯子吗？**
应用本身不联网（除了检查更新）。能不能连上，取决于你本机的 Codex CLI 怎么配置的。

**会收集我的数据吗？**
不会。应用不包含遥测，密钥存在本机，由 Codex CLI 管理。

**和 OpenAI 有关系吗？**
没有。这是个人项目，非官方，与 OpenAI 没有任何关联。

**为什么一定要装 Codex CLI？**
应用是 CLI 的图形界面，不打包固定版本的 CLI。这样你可以随时升级 CLI，不会出现「客户端里的模型版本落后半年」的问题。

**退出后会丢对话吗？**
不会。会话保存在本机，重新打开可以继续。

## 开发

```bash
bash build.sh          # 构建应用
bash build.sh --dmg    # 构建并校验安装镜像
bash Tests/cli.sh      # 离线检查权限模式、审批隔离、归档和排队
bash Tests/composer.sh # 测试原生窗口、输入框和消息定位
```

发布新版前，先改 `build.sh` 里的 `CFBundleShortVersionString`，再跑 `bash build.sh --dmg`，然后在 GitHub 上建同名 Release 并上传 DMG。

## 许可

[MIT](./LICENSE)
