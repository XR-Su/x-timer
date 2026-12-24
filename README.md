# X Timer

X Timer 是一款原生 macOS 菜单栏倒计时应用。点击菜单栏的计时图标即可打开黑色计时面板，应用不占用 Dock。应用图标上的蓝色四分之一圆弧代表默认的 15 分钟。

## 使用

1. 打开 `X Timer.app`，点击菜单栏的计时图标。
2. 初始默认时长为 15 分钟，快捷选项为 `5`、`15`、`25` 分钟。选好时长后点「开始」，计时过程中可以暂停或继续。点右下角的重置图标可回到本轮选定的时长。
3. 点左下角的列表图标管理常用时长。在顶部输入 `1–120` 之间的整数，按回车添加；每行的「⋯」菜单可以设为默认或删除。要删除默认项，请先将另一项设为默认。常用时长和默认项会保存在本机。

计时开始后，菜单栏默认显示剩余时间。右键点菜单栏的计时图标，选「设置…」，可以改为「指针转动」或「静态图标」。点击计时面板外部，或将鼠标移出面板并停留一秒，面板会自动收起。

在「设置…」中将倒计时界面切换为「极简」后，左键点击图标会打开常用时长下拉列表。点选时长会立即开始计时并收起列表。再次打开列表可以暂停、继续或重置。底部可输入分钟数并按回车添加，点击每行右侧的垃圾桶可直接删除该项。删除默认时长后，最短的剩余时长成为默认。清空列表后，标准模式仍可用 15 分钟开始。再次点击图标、点击外部或按 Esc 可收起下拉。界面模式会保存在本机，切换时会保留当前倒计时进度。

首次开始时，macOS 会询问是否允许通知；允许后，到点会收到系统通知。如果计时在 Mac 睡眠期间结束，提醒会在唤醒后补发。计时结束后，可点「再来一次」开始同样时长的新一轮。

## 构建和安装

发布版需要搭载 **Apple Silicon** 的 Mac 和 **macOS 13 或更新版本**。构建需要安装 Xcode。

用 Xcode 打开 [`XTimer.xcodeproj`](XTimer.xcodeproj)，选择 `XTimer` scheme 后运行；也可以在项目根目录执行：

```sh
xcodebuild -project XTimer.xcodeproj -scheme XTimer -configuration Release -destination 'generic/platform=macOS' -derivedDataPath "$PWD/build" build
```

构建成功后，将 `build/Build/Products/Release/X Timer.app` 拖入「应用程序」并打开。`build/` 和 `dist/` 中的本地构建产物不纳入版本控制。

图标的可编辑源稿见 [`XTimer/AppIcon.svg`](XTimer/AppIcon.svg)，应用使用打包后的 [`XTimer/AppIcon.icns`](XTimer/AppIcon.icns)。
