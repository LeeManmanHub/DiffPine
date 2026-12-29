// 获取一对只读的文件版本，图片、行追溯与外部对比共用完全相同的语义。@author liy
using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Text;
using System.Security.Cryptography;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        // 只接受 Git 当前有变化的文件，不能从页面指定任意磁盘文件或 Git 参数。
        private Entry VersionEntry(Request req)
        {
            Verify(req, false);
            Entry file = Find(req);
            bool work = req.kind == "work", index = req.kind == "index";
            if (file.Conflict || (!index && !work && req.kind != "history") ||
                (work && !file.Pending) || (index && !file.Staged))
            { throw new InvalidOperationException(Stale); }
            if (work) { Local(file.Path, true); }
            return file;
        }

        // null 代表一侧不存在。空字节数组代表存在一个空文件。
        private byte[] ReadSide(Request req, Entry file, bool left, int limit)
        {
            bool disk = req.kind == "work";
            string status = disk ? file.Y : file.X;
            if (left ? status == "A" || status == "?" : status == "D") { return null; }
            string path = left && !disk && !String.IsNullOrEmpty(file.Old) ? file.Old : file.Path;
            string version;
            if (req.kind == "history")
            {
                version = !left ? Oid(req.oid) : !String.IsNullOrEmpty(req.source) ? Oid(req.source) :
                    Parents(req.oid).FirstOrDefault();
                if (version == null) { return null; }
            }
            else if (disk && !left)
            {
                using (var stream = File.Open(Local(path, true), FileMode.Open, FileAccess.Read, FileShare.Read))
                {
                    if (stream.Length > limit) { throw new InvalidOperationException("文件超过当前对比工具的大小限制。"); }
                    using (var reader = new BinaryReader(stream)) { return reader.ReadBytes((int)stream.Length); }
                }
            }
            else { version = !disk && left ? Oid(current.head) : ""; }
            var result = git.Exec(new[] { "cat-file", "blob", version + ":" + path }, limit: limit).Require();
            if (result.Truncated) { throw new InvalidOperationException("文件超过当前对比工具的大小限制。"); }
            return result.Bytes;
        }

        // 只把带有效光栅格式标识的数据交给本机图像解码器，不加载 SVG 和引用的外部资源。
        private static string PictureSource(byte[] bytes)
        {
            if (bytes == null || bytes.Length < 12) { return ""; }
            string type = "";
            if (bytes.Take(8).SequenceEqual(new byte[] { 137, 80, 78, 71, 13, 10, 26, 10 })) { type = "png"; }
            else if (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255) { type = "jpeg"; }
            else if (Encoding.ASCII.GetString(bytes, 0, 6) == "GIF89a" || Encoding.ASCII.GetString(bytes, 0, 6) == "GIF87a") { type = "gif"; }
            else if (Encoding.ASCII.GetString(bytes, 0, 4) == "RIFF" && Encoding.ASCII.GetString(bytes, 8, 4) == "WEBP") { type = "webp"; }
            return type == "" ? "" : "data:image/" + type + ";base64," + Convert.ToBase64String(bytes);
        }

        private object Pictures(Request req)
        {
            var item = VersionEntry(req);
            const int limit = 8 * 1024 * 1024;
            var a = ReadSide(req, item, true, limit);
            var b = ReadSide(req, item, false, limit);
            return new { left = PictureSource(a), right = PictureSource(b), before = a == null ? -1 : a.Length, after = b == null ? -1 : b.Length };
        }

        // 按块排空 Git 输出并核对全量摘要。只保留当前窗口，整行跨页或超长单行均不会丢字节。
        private object PageDiff(Request req)
        {
            var item = VersionEntry(req);
            bool search = req.action == "scanDiff";
            int page = search ? 1024 * 1024 : 96 * 1024;
            if (req.skip < 0 || req.skip > Int32.MaxValue - page) { throw new InvalidOperationException(Stale); }
            var bytes = new byte[page + 1];
            int size = 0;
            long total = 0;
            string version;
            using (var digest = SHA256.Create())
            {
                var response = git.Exec(PatchArgs(req, item), limit: 1024, consume: (buffer, length) => {
                    digest.TransformBlock(buffer, 0, length, null, 0);
                    int offset = (int)Math.Min(length, Math.Max(0L, req.skip - total));
                    int take = Math.Min(bytes.Length - size, length - offset);
                    if (take > 0) { Buffer.BlockCopy(buffer, offset, bytes, size, take); size += take; }
                    total += length;
                });
                if (req.kind == "work" && item.Y == "?") { response.Require(0, 1); }
                else { response.Require(); }
                digest.TransformFinalBlock(new byte[0], 0, 0);
                version = Convert.ToBase64String(digest.Hash);
            }
            if (req.skip > total || (!String.IsNullOrEmpty(req.version) && version != req.version))
            { throw new InvalidOperationException("差异在翻页期间已改变，请刷新并重新阅读。"); }
            int count = Math.Min(size, page), last = 0, lines = 0;
            for (int i = 0; i < count; i++)
            {
                if (bytes[i] == 10)
                {
                    last = i + 1;
                    if (!search && ++lines >= 650) { count = last; break; }
                }
            }
            if (size > count)
            {
                if (last > 0) { count = last; }
                else { while (count > 0 && (bytes[count] & 192) == 128) { count--; } }
                if (count == 0) { throw new InvalidOperationException("此文件不是可分段显示的 UTF-8 文本。"); }
            }
            string text;
            try { text = Git.Strict.GetString(bytes, 0, count); }
            catch (DecoderFallbackException) { throw new InvalidOperationException("分段预览只支持 UTF-8 文本，可用外部工具查看。"); }
            return new { text, version, total, next = req.skip + count };
        }

        // --contents 以指定的工作区或索引字节计算归属，避免在审阅暂存版时混入磁盘修改。
        private object Blame(Request req)
        {
            var file = VersionEntry(req);
            bool past = req.kind == "history";
            bool removed = (req.kind == "work" ? file.Y : file.X) == "D";
            string path = !String.IsNullOrEmpty(file.Old) && (removed || !past) ? file.Old : file.Path;
            if (req.skip < 0 || req.skip > 100000000) { throw new InvalidOperationException("行号超出范围。"); }
            byte[] source = ReadSide(req, file, removed, 24 * 1024 * 1024);
            if (source == null || source.Contains((byte)0)) { throw new InvalidOperationException("二进制文件无法逐行追溯。"); }
            string version = Git.Digest(source);
            if (!String.IsNullOrEmpty(req.version) && version != req.version)
            { throw new InvalidOperationException("文件内容已改变，请刷新后重新追溯。"); }
            int total = source.Count(b => b == 10) + (source.Length > 0 && source.Last() != 10 ? 1 : 0);
            if (total <= req.skip) { throw new InvalidOperationException(total == 0 ? "空文件没有可追溯的行。" : "行号已超出文件末尾。"); }
            int next = Math.Min(req.skip + 200, total);
            var args = new List<string> { "blame", "--no-textconv", "--line-porcelain", "-L", (req.skip + 1) + "," + next };
            if (past)
            {
                args.Add(removed ? (!String.IsNullOrEmpty(req.source) ? Oid(req.source) : Parents(req.oid).First()) : Oid(req.oid));
            }
            else
            {
                if (file.X == "A" || file.X == "?" || current.head == "")
                { throw new InvalidOperationException("这个新文件尚未提交，没有历史作者。"); }
                args.AddRange(new[] { "--contents", "-" });
            }
            args.AddRange(new[] { "--", path });
            string raw = git.Exec(args, past ? null : source, limit: 4 * 1024 * 1024).Require().Text;
            return new { raw, next, total, version, removed };
        }
    }
}
