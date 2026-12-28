// 单个冲突文件的确认写入与暂存。@author liy
using System;
using System.IO;
using System.Linq;
using System.Text;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        private string ResolveFile(Request req)
        {
            var data = ReadConflict(req, verified: true);
            if (req.version != data.version) { throw new InvalidOperationException("文件或索引已被修改，原有编辑仍在窗口中。请保存副本并刷新。"); }
            bool side = req.kind == "left" || req.kind == "right";
            if (!side && req.kind != "manual") { throw new InvalidOperationException("请明确选择文件版本。"); }
            bool remove = side && (req.kind == "left" ? !data.leftExists : !data.rightExists);
            if (remove && !req.confirmDelete)
            { throw new InvalidOperationException("选择该版本会删除文件，需要单独确认。"); }
            byte[] bytes = null;
            if (!side)
            {
                if (!data.text || req.message == null || req.message.Contains("\0") || req.message.Contains("\r"))
                { throw new InvalidOperationException("当前版本不支持手动写入，请重新检查文件。"); }
                if (IsMarked(req.message, data.markerWidth)) { throw new InvalidOperationException("合并结果还有冲突标记，请处理后再应用。"); }
                string text = data.eol == "CRLF" ? req.message.Replace("\n", "\r\n") : req.message;
                bytes = Git.Strict.GetBytes(text);
                if (data.bom) { bytes = new byte[] { 239, 187, 191 }.Concat(bytes).ToArray(); }
                if (bytes.Length > MaxMergeBytes * 2) { throw new InvalidOperationException("合并结果不能超过 4 MB。"); }
            }
            string path = Local(data.path, true);
            PreserveFile(data.path, "解决冲突前的工作区文件", () => {
                VerifyMerge(req);
                return Fingerprint(path) == data.hash;
            }, () => {
                if (remove)
                {
                    git.Write(new[] { "rm", "--quiet", "--force", "--", data.path });
                    return;
                }
                if (side)
                {
                    // 使用 Git 自己的 checkout 过滤器，整份采纳同时保存精确的对象和文件模式。
                    int stage = req.kind == "left" ? data.leftStage : data.rightStage;
                    string id = req.kind == "left" ? data.leftId : data.rightId;
                    string mode = data.modes[stage];
                    git.Write(new[] { "checkout-index", "--force", "--stage=" + stage, "--", data.path });
                    git.Write(new[] { "update-index", "--add", "--cacheinfo", mode, Oid(id), data.path });
                    // cacheinfo 不写文件时间信息。只刷新匹配的缓存，跳过其余冲突及未暂存改动。
                    git.Exec(new[] { "update-index", "--unmerged", "--refresh" }, write: true).Require(0, 1);
                }
                else
                {
                    ReplaceBytes(path, bytes);
                    if (Fingerprint(path) != Git.Digest(bytes))
                    { throw new InvalidOperationException("写入后文件再次变化，未暂存。请检查该文件和备份。"); }
                    git.Write(new[] { "add", "--", data.path });
                }
            });
            if (git.Read("ls-files", "-u", "-z", "--", data.path) != "")
            { throw new InvalidOperationException("Git 仍标记该文件有冲突，请刷新检查。"); }
            try { File.Delete(DraftPath(data)); }
            catch (IOException) { /* 草稿清理失败不影响已经完成的文件解决。 */ }
            catch (UnauthorizedAccessException) { }
            lastConflict = null;
            return (remove ? "已确认删除并暂存 " : "已解决并暂存 ") + data.path;
        }
    }
}
