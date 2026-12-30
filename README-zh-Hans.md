<img src=".github/assets/EdgeMark.svg" alt="EdgeMark" width="128" align="left" />

<b><font>EdgeMark</font></b>

 一款原生 macOS 侧边栏 Markdown 笔记应用。离你永远只有一次边缘滑动之遥。

<br clear="all" />

<p align="center">
  <a href="README.md">English</a> · <b>简体中文</b> · <a href="README-hi.md">हिन्दी</a> · <a href="README-ES.md">Español</a> · <a href="README-de.md">Deutsch</a>
</p>

<p align="center">
  <a href="https://github.com/Ender-Wang/EdgeMark/releases"><img src="https://img.shields.io/github/v/release/Ender-Wang/EdgeMark?label=Latest%20Release&color=green" alt="Latest Release" /></a>
  <a href="https://github.com/Ender-Wang/EdgeMark/releases"><img src="https://img.shields.io/github/downloads/Ender-Wang/EdgeMark/total?color=green" alt="Total Downloads" /></a>
  <br />
  <img src="https://img.shields.io/badge/Swift-6.2-orange?logo=swift" alt="Swift" />
  <img src="https://img.shields.io/badge/macOS-15.7+-black?logo=apple" alt="macOS" />
  <a href="LICENSE"><img src="https://img.shields.io/github/license/Ender-Wang/EdgeMark?color=blue" alt="License" /></a>
</p>

**EdgeMark 的由来：** [SideNotes](https://www.apptorium.com/sidenotes) 把交互做到了极致——一个从屏幕边缘滑出的笔记面板，永远只需一次手势。但它是闭源且付费的，无法贡献、定制，也无法核实它如何处理你的数据。

EdgeMark 是开源替代方案：**轻量、Markdown 优先**，供你审查、修改和扩展。你的笔记是磁盘上的纯 `.md` 文件——可在任何编辑器中打开，用任何服务同步，按你喜欢的方式备份。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".github/assets/screenshot-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset=".github/assets/screenshot-light.png" />
    <img alt="EdgeMark Screenshots" src=".github/assets/screenshot-light.png" />
  </picture>
</p>

# 安装

```bash
brew install --cask ender-wang/tap/edgemark
```

或从 [Releases](https://github.com/Ender-Wang/EdgeMark/releases) 下载最新 `.dmg`，安装后在终端运行：

```bash
xattr -cr /Applications/EdgeMark.app
```

---

# 功能特性

🪟 **侧边面板**

- 🔲 无边框浮动面板，全高度，始终置顶
- 🖥️ 在所有虚拟桌面及全屏应用旁均可使用
- ✨ 平滑的滑入/滑出或渐变动画（可配置），支持边缘激活——将鼠标移至屏幕边缘即可唤出
- 🖱️ 点击面板外部或按 Escape 可收起面板。编辑器获得焦点时，即使开启了自动隐藏，移出鼠标也不会收起面板。
- 📌 固定以保持面板开启——不受焦点切换、鼠标移出和空间切换影响（方便来回复制粘贴）
- 🔘 边缘切换模式——触碰边缘打开面板并在你来回复制文本时保持开启，再次触碰关闭（无需 ⌘P）；默认仍为自动隐藏
- 📐 多显示器支持——可选择从左侧或右侧唤出面板。显示器错位排列时，未与其他屏幕相接的边缘也能触发，在屏幕之间移动鼠标不会误触。
- ⚙️ 点击打开菜单——在「设置 → 行为 → 菜单」中关闭「悬停时打开菜单」后，「更多操作」「排序」和「设置」菜单仅在点击时打开。默认开启悬停。
- ↔️ 可调宽度——拖动内侧边缘调整，重启后保留
- 🧭 视图模式——可在设置中选择默认、分栏或卡片；宽屏分栏模式提供可拖动并持久保存的浏览器/编辑器分隔，卡片模式则以自适应液态玻璃瀑布流排列有界的笔记预览，以及带方形笔记摘要的文件夹卡片
- 🪟 面板样式——在半透明和不透明面板背景之间切换
- 🎨 面板色调——从精选配色中选择（系统、石墨灰、板岩蓝、沙色、鼠尾草绿、玫瑰粉）
- 🫧 macOS 26+ 液态玻璃——默认启用并跟随系统外观，也可关闭以使用经典设计；macOS 15.7 会自动使用经典外观

✍️ **Markdown 编辑**

- 👁️ 基于 TextKit 2 的原生所见即所得编辑器，由 [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine) 驱动
- 📑 文档大纲——从编辑器顶部打开大纲，编辑时可在笔记旁查看一至六级标题。滚动时，当前章节的标题会加粗。点击标题即可跳转。
- 📝 完整 Markdown：标题、粗体、斜体、代码、列表、任务列表、引用、链接、表格、wiki 链接
- 🖼️ 内联图片——粘贴（`⌘V`）或拖拽嵌入；作为附属资源文件与笔记同目录存放
- ✅ 已勾选的任务项自动加删除线；取消勾选即恢复
- ▫️ 自定义任务复选框符号——在设置中为 `- [ ]`/`- [x]` 任务项选择形状（方形、圆形、菱形、盾形、三角形、星形、六边形、心形）；仅显示层，笔记保持标准 Markdown
- 📋 代码块——可直接切换语法高亮语言，也可一键复制代码内容，不含 Markdown 围栏标记。
- 🔴 原生拼写检查、语法检查和自动更正（macOS 系统词典）
- ⚡ 斜杠命令（`/h1`、`/todo`、`/code`、`/quote`、`/table`、`/divider` 等）
- ⌨️ 格式化快捷键：`⌘B` 粗体、`⌘I` 斜体、`⌘E` 行内代码、`⌘K` 链接、`⇧⌘X` 删除线
- 🔗 点击渲染后的链接在浏览器中打开
- 🔍 查找与替换（`⌘F`）
- 🔤 可自定义编辑器字体和字号——通过系统字体面板选择任意已安装字体并实时预览
- 🧮 LaTeX 渲染——块级（`$$...$$`）和行内（`$...$`），由 SwiftMath 驱动

🗂️ **笔记与存储**

- 📄 纯 `.md` 文件，无注入头部——可在任何编辑器打开，用任何服务同步；元数据存放在隐藏的 `.edgemark/meta.json` 附属文件中
- 📝 基于文件名的标题——笔记标题就是去掉 `.md` 的原始文件名；完整 Markdown 文档（包括首个标题）始终可见、可编辑，扫描外部目录时不会重命名或改写笔记
- 🏷️ 上下文标题栏——笔记与文件夹名称会持续显示在顶部；短暂悬停可查看完整路径和笔记日期，点击笔记标题即可重命名
- 📁 Finder 风格的拖放整理——将笔记拖入文件夹、将文件夹拖入其他文件夹，或将一条笔记拖到另一条笔记上以将它们归入新文件夹；无效放置会被拒绝，名称冲突使用现有提醒，光标旁会显示小型预览
- 🎨 自定义文件夹颜色——右键 → 文件夹颜色，用配色为任意文件夹图标着色
- 📂 多个存储位置——可从菜单栏（临时切换，重启后恢复）或设置中切换不同的笔记目录（如工作与个人）；可选在每次打开应用时选择使用哪一个
- 💾 1 秒防抖自动保存
- 🔍 搜索在查询为空时显示按最近修改排序的全部笔记——一个快捷的“最近笔记”流
- 🏷️ Finder 风格的颜色标签（红、橙、黄、绿、蓝、紫、灰），标签可重命名；每条笔记支持多标签
- 🎯 搜索内的标签筛选——点击标签圆点缩小结果，多选为“或”关系，可与文本搜索组合
- ☑️ 原生 macOS 多选——点击 / ⇧-点击 / ⌘-点击行，框选拖拽批量选中，再从右键菜单批量**移动**、**打标签**或**删除**；批量中的冲突会排队并可逐一解决
- 🔄 外部文件同步——面板打开时检测来自其他应用的编辑；双方都改动时弹出提示
- 🗑️ 废纸篓，30 天自动清除，只读预览
- 👁️ 悬停预览——将鼠标悬停在笔记或文件夹行上，即可在列表旁的浮动面板中预览其内容；笔记预览渲染完整 Markdown（含图片），文件夹预览显示子文件夹和其中的所有笔记

⌨️ **键盘与快捷键**

- 🌐 全局快捷键：`Ctrl+Shift+Space` 从任意应用切换（可自定义）
- 🎹 在「设置 → 键盘」中自定义全部 8 个面板快捷键，EdgeMark 会自动检测冲突。
- ⏱️ 可配置的激活延迟和角落排除区
- 🔑 默认面板快捷键：`⌘N` 新建笔记、`⇧⌘N` 新建文件夹、`⌘F` 搜索、`⌘P` 固定/取消固定
- 📋 `⇧⌘C` 复制路径——复制所选笔记、文件夹或混合选择的绝对路径，每行一个；未选择任何行时不执行操作
- 📑 `⇧⌘T` 显示或隐藏文档大纲。
- 👁️ `空格` 快速预览——选中笔记或文件夹后按 `空格` 预览；`↑↓` 浏览，`空格`/`ESC` 关闭
- 👆 在标题栏双指右滑返回（可配置开关和灵敏度）
- 👆 在编辑器上双指左/右滑动或 `⌘←`/`⌘→` 在当前文件夹的笔记之间切换

🔄 **自动更新与 CI/CD**

- 🔔 应用内更新检查（GitHub Releases，24 小时节流）
- 📦 带进度条下载、SHA256 校验、安装并重启
- ⚙️ GitHub Actions 构建流水线（未签名 Release、DMG、SHA256）
- 🍺 Homebrew Cask 安装

🌟 **体验优化**

- 🌗 外观覆盖：系统、浅色或深色模式
- 📌 常驻菜单栏（无 Dock 图标）
- 🚀 登录时启动
- 📋 复制为纯文本、Markdown 或富文本——编辑器内选中感知的右键菜单
- 🎨 所有右键菜单均使用 SF Symbol 图标
- 🔀 平滑的定向页面过渡
- 🌍 English + 简体中文 + हिन्दी + Español + Deutsch（基于 JSON，易于贡献）

---

# 贡献

架构概览、源码目录树、关键模式、本地化指南和开发环境配置，见 [CONTRIBUTING.md](CONTRIBUTING.md)。

---

# 许可证

EdgeMark 基于 [GNU General Public License v3.0](LICENSE) 授权。

# 致谢

EdgeMark 构建于以下开源项目之上：

| 项目 | 许可证 | 说明 |
|---------|---------|-------------|
| [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine) | Apache 2.0 | 基于 TextKit 2 和 NSTextView 的原生 Markdown 编辑器，通过 JavaScriptCore 运行 [highlight.js](https://github.com/highlightjs/highlight.js) 实现语法高亮，使用 [SwiftMath](https://github.com/mgriebling/SwiftMath) 渲染 LaTeX。 |
| [SwiftFormat](https://github.com/nicklockwood/SwiftFormat) | MIT | 构建流水线中使用的代码格式化工具 |

---

# Star 历史

<a href="https://star-history.com/#Ender-Wang/EdgeMark&Date">
 <picture>
   <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=Ender-Wang/EdgeMark&type=Date&theme=dark" />
   <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=Ender-Wang/EdgeMark&type=Date" />
   <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=Ender-Wang/EdgeMark&type=Date" />
 </picture>
</a>
