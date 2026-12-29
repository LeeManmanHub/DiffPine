// 工作区只监听磁盘事件，不在定时器里反复执行 Git。@author liy
using System;
using System.Collections.Generic;
using System.IO;

namespace DiffPine
{
    internal sealed partial class Repository
    {
        internal RepositoryMonitor MonitorChanges()
        {
            string common = Path.GetFullPath(git.Read("rev-parse", "--path-format=absolute", "--git-common-dir").TrimEnd('\r', '\n'));
            return new RepositoryMonitor(Root, gitDir, common);
        }
    }

    // 批量编译、文件原子替换和 Git 移动索引都会产生多次通知。只保留一次待刷新信号。
    internal sealed class RepositoryMonitor : IDisposable
    {
        private readonly List<FileSystemWatcher> listeners = new List<FileSystemWatcher>();
        private readonly object gate = new object();
        private DateTime first, last, sent;
        private bool pending;

        internal RepositoryMonitor(string root, string index, string common)
        {
            try
            {
                Listen(root, false);
                Listen(index, true);
                if (!String.Equals(index, common, StringComparison.OrdinalIgnoreCase)) { Listen(common, true); }
            }
            catch { Dispose(); throw; }
        }

        private void Listen(string root, bool metadata)
        {
            var watcher = new FileSystemWatcher(root) {
                IncludeSubdirectories = true, InternalBufferSize = 32768,
                NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.FileName | NotifyFilters.DirectoryName | NotifyFilters.Size
            };
            listeners.Add(watcher);
            FileSystemEventHandler update = (sender, ev) => { if (Relevant(ev.Name, metadata)) { Dirty(); } };
            watcher.Created += update;
            watcher.Deleted += update;
            watcher.Changed += update;
            watcher.Renamed += (sender, ev) => {
                if (Relevant(ev.Name, metadata) || Relevant(ev.OldName, metadata)) { Dirty(); }
            };
            watcher.Error += (sender, ev) => Dirty();
            watcher.EnableRaisingEvents = true;
        }

        private static bool Relevant(string name, bool metadata)
        {
            if (String.IsNullOrEmpty(name)) { return true; }
            if (!metadata) { return !name.StartsWith(".git\\", StringComparison.OrdinalIgnoreCase); }
            // 忽略对象库和读操作的临时锁，避免形成刷新循环。
            return name == "index" || name == "HEAD" || name == "config" || name == "packed-refs" ||
                name == "info\\exclude" || name.EndsWith("_HEAD", StringComparison.Ordinal) ||
                name.StartsWith("refs\\", StringComparison.Ordinal) || name.StartsWith("rebase-", StringComparison.Ordinal);
        }

        private void Dirty()
        {
            lock (gate)
            {
                last = DateTime.UtcNow;
                if (!pending) { first = last; pending = true; }
            }
        }

        // 持续写入时最多每 4 秒取一次，安静 450 ms 后取最终状态。
        internal bool Take()
        {
            lock (gate)
            {
                var now = DateTime.UtcNow;
                if (!pending || (now - sent).TotalMilliseconds < 800 ||
                    ((now - last).TotalMilliseconds < 450 && (now - first).TotalSeconds < 4)) { return false; }
                pending = false;
                sent = now;
                return true;
            }
        }

        public void Dispose()
        {
            foreach (var listener in listeners) { listener.Dispose(); }
            listeners.Clear();
        }
    }
}
