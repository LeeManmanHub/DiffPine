// 仅供本机 DLL 回调的 Git 进程与备份适配。WebView 无法提供命令数组。@author liy
using System;
using System.Linq;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        private sealed class Invocation
        {
            public string[] args { get; set; }
            public string[] paths { get; set; }
            public string input { get; set; }
            public string target { get; set; }
            public bool write { get; set; }
            public bool network { get; set; }
        }

        // 将可信快照和用户请求分开取值。内部计划永远不从 Request 还原。
        private string Execute(Request req, SyncPlan plan = null)
        {
            var input = new {
                req.action, current.head, current.branch, current.raw, current.operation, current.mergeHead,
                plan = plan == null ? "" : plan.secret, kind = req.kind ?? "", remote = req.remote ?? "",
                target = req.target ?? "", source = req.source ?? "", oid = req.oid ?? "", version = req.version ?? "",
                req.track, req.confirmDelete, path = req.path ?? "", paths = req.paths ?? new string[0], message = req.message ?? "",
                query = req.query ?? "", req.skip
            };
            using (var selection = ((req.action == "commit" || req.action == "shelfSave") && req.kind == "selected") ||
                ((req.action == "commit" || req.action == "planPreview") && req.kind == "plan") ? new SelectionIndex(gitDir) : null)
            {
                return Engine.Run(input, (name, data) => {
                    switch (name)
                    {
                        case "read": return git.Read(Engine.Codec().Deserialize<string[]>(data));
                        case "write":
                            var write = Engine.Codec().Deserialize<Invocation>(data);
                            git.Write(write.args, String.IsNullOrEmpty(write.input) ? null : Git.Strict.GetBytes(write.input));
                            return "";
                        case "attempt": return Attempt(Engine.Codec().Deserialize<Invocation>(data));
                        case "index":
                            var index = Engine.Codec().Deserialize<Invocation>(data);
                            foreach (string path in index.paths) { Local(path, true); }
                            ChangeIndex(req, req.paths.Distinct(StringComparer.Ordinal).Select(p => current.Files[p]),
                                () => git.Write(index.args, Git.Strict.GetBytes(String.Join("\0", index.paths) + "\0")));
                            return "";
                        case "rollbackHash": return Fingerprint(Local(data, true));
                        case "applyRollback":
                            ApplyRollback(req, Engine.Codec().Deserialize<Invocation>(data));
                            return "";
                        case "planDiff":
                            var part = Engine.Codec().Deserialize<Request>(data);
                            if (part.kind != "index" && part.kind != "work") { throw new InvalidOperationException(Stale); }
                            return Engine.Codec().Serialize(Diff(part));
                        case "temporaryIndex":
                            var call = Engine.Codec().Deserialize<Invocation>(data);
                            var bytes = String.IsNullOrEmpty(call.input) ? null : Git.Strict.GetBytes(call.input);
                            return git.Exec(call.args, bytes, write: true, temporaryIndex: selection.FileName).Require().Text;
                        case "shelveNew":
                            var fresh = Engine.Codec().Deserialize<Invocation>(data);
                            foreach (var path in fresh.paths)
                            {
                                var entry = current.Files[path];
                                if (entry.X != "?" || entry.Y != "?") { throw new InvalidOperationException(Stale); }
                                var full = Local(path, true);
                                string blob = git.Read("rev-parse", "--verify", Oid(fresh.target) + "^3:" + path).Trim();
                                // 再次比对 Git 实际存下的对象前先保留原始字节，防止过滤器和换行转换丢失原稿。
                                PreserveFile(path, "临时保存新文件",
                                    () => git.Read("hash-object", "--", path).Trim() == blob,
                                    () => System.IO.File.Delete(full));
                            }
                            return "";
                        case "workPath": Local(data, true); return "";
                        case "appendIgnore": return AppendIgnore(data);
                        case "digest": return Git.Digest(data);
                        case "path": Local(data, false); return "";
                        case "display": return DisplayRemote(data);
                        case "sanitize": return CleanNetworkMessage(data);
                        case "newTree": return CheckNewTree(Engine.Codec().Deserialize<Invocation>(data));
                        case "inspectTree": return InspectTree(data);
                        case "operation": return Operation();
                        case "verify": Verify(req, true); return "";
                        case "verifyMerge": VerifyMerge(req); return "";
                        case "mergeHead": return OperationValue("MERGE_HEAD");
                        case "remember": startedMerge = plan; return "";
                        default: throw new InvalidOperationException("本机调用无效。");
                    }
                });
            }
        }

        private string Attempt(Invocation call)
        {
            var value = git.Exec(call.args, write: call.write);
            string problem = "";
            if (value.Code != 0)
            {
                try { value.Require(); }
                catch (InvalidOperationException ex) { problem = call.network ? CleanNetworkMessage(ex.Message) : ex.Message; }
            }
            // 网络回显有时使用系统编码。仅解析 Git 的机器可读状态，错误先做地址脱敏。
            string text = call.network ? Git.Utf8.GetString(value.Bytes) : value.Text;
            return Engine.Codec().Serialize(new { code = value.Code, text, error = problem });
        }
    }
}
