// 一次提交独占一个索引，失败或取消时清理它，绝不替换现有索引文件。@author liy
using System;
using System.IO;

namespace DiffPine
{
    internal sealed class SelectionIndex : IDisposable
    {
        internal readonly string FileName;

        internal SelectionIndex(string gitDir)
        {
            FileName = Path.Combine(gitDir, "diffpine-index-" + Guid.NewGuid().ToString("N"));
        }

        public void Dispose()
        {
            try { File.Delete(FileName); }
            catch (IOException) { /* 文件仍被其他进程占用时，不能把已成功的提交报告成失败。 */ }
            catch (UnauthorizedAccessException) { /* 保留无法清理的临时文件。 */ }
        }
    }
}
