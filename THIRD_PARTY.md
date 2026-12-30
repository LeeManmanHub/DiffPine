# DiffPine · 依赖与参考

[MIT](LICENSE) 适用于本项目自有代码。下列组件保留各自的版权、许可及使用条件。下表列出便携包中的通知文件。

| 来源 | 使用范围 | 许可或随包说明 |
| --- | --- | --- |
| [MoonBit core](https://github.com/moonbitlang/core) 与 MoonBit runtime | JS 界面、原生计算库 | Apache-2.0，MoonBit-Core-LICENSE.txt。Runtime copyright 2026 International Digital Economy Academy |
| [CodeMirror 6](https://codemirror.net/) 与 [Lezer](https://lezer.codemirror.net/) 等 | 冲突编辑、语法和搜索 | Editor-LICENSES.txt，由 esbuild 实际输入生成，包含每个包的版本、版权与许可 |
| [Microsoft WebView2](https://www.nuget.org/packages/Microsoft.Web.WebView2/1.0.3537.50) | WinForms 控件、加载器 | WebView2-LICENSE.txt、WebView2-NOTICE.txt |
| [Zig](https://ziglang.org/) 和 [MinGW-w64](https://www.mingw-w64.org/) | 编译 DLL、C 运行时 | Zig-LICENSE.txt、MinGW-LICENSE.txt |

ZIP 版调用本机 [Git for Windows](https://gitforwindows.org/)。单文件版另外内嵌未经修改的 [MinGit-2.56.1.2-64-bit.zip](https://github.com/git-for-windows/git/releases/tag/v2.56.1.windows.2)，仅在本机缺少 Git 时使用。Git 采用 GPL v2，见 [对应版本源代码](https://github.com/git-for-windows/git/tree/v2.56.1.windows.2) 和 [构建脚本](https://github.com/git-for-windows/build-extra/tree/main/mingit)。随包保留 MinGit 的 LICENSE.txt、etc/package-versions.txt 与各组件的许可文件。

Windows、.NET Framework 和 WebView2 Runtime 由系统或用户提供。esbuild 和 resvg-js 只用于构建，具体版本见 editor/package-lock.json。jsdom 只用于无窗口测试。

## 设计与验证

目录树、双栏审阅与三方合并的交互参考 [IntelliJ IDEA](https://www.jetbrains.com/idea/) 的使用习惯。产品设计阶段对比过 Twiglane，视觉氛围参考[公开界面演示](https://x.com/guanmo_ai/status/2137424807549628689)。上述参考限于交互和风格，演示使用本仓库生成的本地样例。第三方产品名称归各自权利人所有。未将这些产品的代码、商标图形或演示视频作为项目依赖。
