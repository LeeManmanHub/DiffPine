// Windows 资源管理器中的版本标识。@author liy
using System.Reflection;
using System.Runtime.InteropServices;

[assembly: AssemblyTitle("DiffPine")]
[assembly: AssemblyDescription("按目录审阅 Git 改动和提交记录")]
[assembly: AssemblyCompany("liy")]
[assembly: AssemblyProduct("DiffPine")]
[assembly: AssemblyVersion("1.2.2.0")]
[assembly: AssemblyFileVersion("1.2.2.0")]
#if DESKTOP_TRIAL
[assembly: AssemblyInformationalVersion("1.2.2-local")]
#endif
[assembly: ComVisible(false)]
