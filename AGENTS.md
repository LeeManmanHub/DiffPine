# DiffPine 本机试用

在仓库所有者的 Windows 开发机上完成软件更新后，用 PowerShell 7 和本机已有的构建缓存运行 `./build.ps1 -CacheDir $cache -Desktop -Check`。步骤见 [构建说明](docs/BUILD.md)。

确认桌面上的 `DiffPine.exe` 与通过检查的单文件包摘要一致，回复时附上桌面路径。沿用同一文件名覆盖旧版，留给用户自行双击试用。
