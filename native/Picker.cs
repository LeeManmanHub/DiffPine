// 使用 Windows 的现代文件夹选择器，支持地址栏粘贴路径。@author liy
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace DiffPine
{
    internal static class Picker
    {
        [ComImport, Guid("DC1C5A9C-E88A-4DDE-A5A1-60F82A20AEF7")]
        private class DialogClass { }

        [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("42f85136-db7e-439c-85f1-e4075d135fc8")]
        private interface IDialog
        {
            [PreserveSig] int Show(IntPtr hwnd);
            void SetFileTypes(uint count, IntPtr specs);
            void SetFileTypeIndex(uint index);
            void GetFileTypeIndex(out uint index);
            void Advise(IntPtr sink, out uint cookie);
            void Unadvise(uint cookie);
            void SetOptions(uint options);
            void GetOptions(out uint options);
            void SetDefaultFolder(IItem item);
            void SetFolder(IItem item);
            void GetFolder(out IItem item);
            void GetCurrentSelection(out IItem item);
            void SetFileName([MarshalAs(UnmanagedType.LPWStr)] string name);
            void GetFileName([MarshalAs(UnmanagedType.LPWStr)] out string name);
            void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string text);
            void SetOkButtonLabel([MarshalAs(UnmanagedType.LPWStr)] string text);
            void SetFileNameLabel([MarshalAs(UnmanagedType.LPWStr)] string text);
            void GetResult(out IItem item);
        }

        [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe")]
        private interface IItem
        {
            void BindToHandler(IntPtr context, ref Guid handler, ref Guid iid, out IntPtr result);
            void GetParent(out IItem item);
            void GetDisplayName(uint kind, [MarshalAs(UnmanagedType.LPWStr)] out string name);
        }

        internal static string Select(IWin32Window owner)
        {
            var dialog = (IDialog)new DialogClass();
            IItem item = null;
            try
            {
                uint options;
                dialog.GetOptions(out options);
                dialog.SetOptions(options | 0x20 | 0x40 | 0x800 | 0x8);
                dialog.SetTitle("打开本地 Git 仓库");
                dialog.SetOkButtonLabel("打开仓库");
                int result = dialog.Show(owner.Handle);
                if (result == unchecked((int)0x800704C7)) { return ""; }
                Marshal.ThrowExceptionForHR(result);
                dialog.GetResult(out item);
                string path;
                item.GetDisplayName(0x80058000, out path);
                return path;
            }
            finally
            {
                if (item != null) { Marshal.ReleaseComObject(item); }
                Marshal.ReleaseComObject(dialog);
            }
        }
    }
}
