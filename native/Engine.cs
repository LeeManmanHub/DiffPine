// 本地 MoonBit 动态库的同步调用边界。回调使用独立缓冲，绝不跨 ABI 抛出异常。@author liy
using System;
using System.Runtime.InteropServices;
using System.Web.Script.Serialization;

namespace DiffPine
{
    internal static class Engine
    {
        private static readonly object Gate = new object();
        internal static JavaScriptSerializer Codec()
        { return new JavaScriptSerializer { MaxJsonLength = 128 * 1024 * 1024, RecursionLimit = 36 }; }

        [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
        private delegate IntPtr Host(IntPtr name, int count, IntPtr args, int length, out int size);

        [DllImport("DiffPineCore.dll", CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Unicode, ExactSpelling = true)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.AssemblyDirectory | DllImportSearchPath.System32)]
        private static extern IntPtr dp_run(string json, int size, Host host, out int length);
        [DllImport("DiffPineCore.dll", CallingConvention = CallingConvention.Cdecl)]
        [DefaultDllImportSearchPaths(DllImportSearchPath.AssemblyDirectory | DllImportSearchPath.System32)]
        private static extern void dp_release(IntPtr text);

        // 一次调用期间由托管端持有最近的回复，下一次回调或退出时释放。
        internal static string Run(object input, Func<string,string,string> execute = null)
        {
            string data = Codec().Serialize(input);
            IntPtr buffer = IntPtr.Zero, result = IntPtr.Zero;
            Host bridge = delegate(IntPtr name, int count, IntPtr args, int length, out int size) {
                string reply;
                try { if (execute == null) { throw new InvalidOperationException("此操作不允许访问本机。"); }
                    reply = "+" + execute(Marshal.PtrToStringUni(name, count), Marshal.PtrToStringUni(args, length)); }
                catch (Exception ex) { reply = "-" + ex.Message; }
                Marshal.FreeHGlobal(buffer);
                buffer = IntPtr.Zero;
                buffer = Marshal.StringToHGlobalUni(reply);
                size = reply.Length;
                return buffer;
            };
            lock (Gate)
            {
                try
                {
                    int len;
                    result = dp_run(data, data.Length, bridge, out len);
                    string response = Marshal.PtrToStringUni(result, len);
                    if (response.StartsWith("+", StringComparison.Ordinal)) { return response.Substring(1); }
                    throw new InvalidOperationException(response.TrimStart('-'));
                }
                finally
                {
                    if (result != IntPtr.Zero) { dp_release(result); }
                    Marshal.FreeHGlobal(buffer);
                    GC.KeepAlive(bridge);
                }
            }
        }
    }
}
