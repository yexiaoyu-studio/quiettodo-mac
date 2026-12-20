# QuietTodo · 待办

一块悬浮在桌面上的本地待办。不用注册，不用打开项目管理工具，想起一件事就记，做完就勾掉。

## 下载安装

[下载 QuietTodo 1.8.4（Mac）](https://github.com/yexiaoyu-studio/quiettodo-mac/releases/download/v1.8.4/QuietTodo-1.8.4-Mac.zip)。解压后把 `QuietTodo.app` 拖入「应用程序」，无需 Xcode。

支持 macOS 13 或更新版本，包含 Apple 芯片及 Intel 架构（已在 Apple 芯片 Mac 上验证）。此构建未经 Apple 公证，首次打开时系统可能显示安全提示。升级时先退出旧版，再替换同名应用，保留本机待办与设置。

## 界面

| 分组待办 | 完成统计 |
| --- | --- |
| ![浅色待办列表，包含可拖放的空分组](docs/images/quiettodo-list.jpg) | ![今天、本周、本月完成数及本月明细](docs/images/quiettodo-stats.jpg) |

截图来自 macOS 1.8.4，使用虚构的待办。

## 能做什么

- **随手记**：常驻菜单栏，支持置顶、悬停展开和搜索（`⌘F`）。
- **分组**：拖到组标题或整个分组内即可换组；删除分组只会把任务移到「未分组」。
- **批量粘贴**：把多行清单粘到新增框，确认后拆成多条任务，可整批撤销。
- **完成统计**：看今天、本周、本月的完成数；本周可以按天查看。旧任务没有完成时间的，不计入统计。
- **外观**：深浅主题、彩色任务、可调字号与透明度。macOS 26 上使用系统液态玻璃控件，旧系统使用普通材质。

## 构建和使用

此仓库的首个公开版本是 **macOS 1.8.4**。App 最低支持 macOS 13，包含 Apple 芯片和 Intel 两种架构；本次在 Apple 芯片上验证。当前仓库不包含 Windows 版。

构建需要支持 macOS 26 SDK 的 Xcode 或命令行工具：

```sh
bash scripts/build.sh
open dist/QuietTodo.app
```

从旧版升级时先退出待办，再替换同名的 `QuietTodo.app`。待办和外观设置沿用 `~/Library/Application Support/QuietTodo/tasks.json`；旧版的任务状态会保留。

## 本地数据和测试

待办只保存在本机，不上传、不跨设备同步。发布包是本地签名构建，未经 Apple 公证。自己构建的应用也会使用上述数据目录，不要让两个版本同时运行。

```sh
dist/QuietTodo.app/Contents/MacOS/QuietTodo --self-test
dist/QuietTodo.app/Contents/MacOS/QuietTodo --ui-self-test
dist/QuietTodo.app/Contents/MacOS/QuietTodo --upgrade-self-test
```

自测只写临时测试数据，不读取现有待办。源码、构建说明和图标在本仓库，使用 MIT 许可证。
