# MarkNote

MarkNote 是一款本地优先的 macOS 笔记与开发工具应用。使用 Markdown 文件保存文档，数据保留在用户选择的本地文件夹中。

## 功能

- Markdown 富文本编辑、代码高亮、表格、图片和自动保存
- 笔记库文件树、全文搜索、文件变更感知及冲突保护
- 灵感卡片、快捷记录、卡片合并与归档
- 独立工作流画布，支持节点编辑、连线和文件保存
- JSON 工具支持格式化、压缩、转义、树形浏览和转换
- XML 工具支持格式化、校验、树形浏览和导出
- 浅色、深色、护眼外观及多种正文宽度

## 安装

在 [GitHub Releases](https://github.com/Professor-Jiang/MD-Reader/releases) 下载 [MarkNote-arm64.dmg](https://github.com/Professor-Jiang/MD-Reader/releases/download/v1.9.5/MarkNote-arm64.dmg)。此安装包适用于 Apple Silicon Mac。打开 DMG，将 MarkNote 拖入 Applications 文件夹即可。

安装包采用 ad-hoc 签名，尚未公证。Intel Mac 可从源码构建。

当前仓库提供源码，DMG 可由开发者使用以下命令生成。

```sh
./scripts/package-dmg.sh
```

生成文件位于 dist/。本地构建采用 ad-hoc 签名，正式分发仍需 Developer ID 签名和公证。

## 环境

macOS 13 或更新版本，安装 Xcode Command Line Tools。

```sh
xcode-select --install
./scripts/build-app.sh
open dist/MarkNote.app
```

构建脚本生成当前机器架构的应用并进行本地 ad-hoc 签名。生成的应用位于 `dist/MarkNote.app`。

## 前端开发

编辑器和 JSON 工具使用离线打包的 Web 资源。修改 Editor 中的代码后可重新生成资源。

```sh
npm --prefix Editor ci
npm --prefix Editor run build
./scripts/build-app.sh
```

## 项目结构

- `Sources/MarkNote/` 原生 SwiftUI、AppKit、WebKit 和本地存储
- `Editor/` 编辑器及工具的前端源码
- `Sources/MarkNote/Resources/` 离线资源和应用图标
- `scripts/` 构建与检查脚本
- `Tests/` 测试目录

## 数据与隐私

笔记以本地 Markdown 文件保存，附件存储在笔记库中。全文索引可重建。应用不提供云同步服务，用户可自行备份或同步文件夹。

仓库忽略本地 Markdown 笔记、附件、依赖目录和构建产物。请避免将个人数据放入源码资源目录。
