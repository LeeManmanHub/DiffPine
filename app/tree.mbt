///|
/// 目录模型由核心库计算，提交选择与当前视图仍由工作台决定。@author liy
using @gitcore {type Folder, matches}

///|
fn make_tree(files : Array[Change], seen : Map[String, Bool]) -> Folder {
  @gitcore.make_tree(files, seen, selected=included, index=f => {
    (is_index() && f.staged()) || is_past()
  })
}
