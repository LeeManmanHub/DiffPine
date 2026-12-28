///|
/// UI 和本地引擎共用同一份解析器，Git 的 NUL 路径规则只维护一次。@author liy
using @gitcore {
  type Change,
  type Revision,
  parse_status,
  parse_changes,
  parse_log,
  belongs,
  filename,
  dirname,
}
