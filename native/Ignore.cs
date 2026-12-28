// 只向当前仓库根目录的 .gitignore 追加一条由 MoonBit 生成的规则。@author liy
using System;
using System.IO;
using System.Text;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        // 保留原始字节、换行和未提交的编辑，不对索引执行任何操作。
        private string AppendIgnore(string rule)
        {
            string path = Local(".gitignore", true);
            using (var stream = new FileStream(path, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
            {
                long size = stream.Length;
                if (size > PreviewLimit) { throw new InvalidOperationException(".gitignore 过大，请手动编辑。"); }
                var bytes = new byte[(int)size];
                int offset = 0;
                while (offset < bytes.Length)
                {
                    int count = stream.Read(bytes, offset, bytes.Length - offset);
                    if (count == 0) { throw new EndOfStreamException(); }
                    offset += count;
                }
                string text;
                try { text = Git.Strict.GetString(bytes).TrimStart((char)0xfeff); }
                catch (DecoderFallbackException)
                { throw new InvalidOperationException(".gitignore 不是 UTF-8，已保留原文件，请手动编辑。"); }
                if (text.IndexOf('\0') >= 0)
                { throw new InvalidOperationException(".gitignore 含二进制内容，已取消写入。"); }
                foreach (var line in text.Split('\n'))
                {
                    if (line.TrimEnd('\r') == rule) { return ".gitignore 中已存在此规则，未重复添加。"; }
                }
                string newline = text.Contains("\r\n") ? "\r\n" : "\n";
                string separator = text.Length == 0 || text.EndsWith("\n", StringComparison.Ordinal) ? "" : newline;
                byte[] suffix = Git.Strict.GetBytes(separator + rule + newline);
                try
                {
                    stream.Write(suffix, 0, suffix.Length);
                    stream.Flush(true);
                }
                catch (IOException)
                {
                    stream.SetLength(size);
                    throw;
                }
            }
            return "已添加到 .gitignore，未暂存任何文件。";
        }
    }
}
