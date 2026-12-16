# 事故记录：BOM 导致名册读空（2026-12-05）

## 发生了什么

在验图过程中（Round 10），我用 PowerShell 改写用户的真实名册文件
`~/.mode-bot/.mode/v2/teammates.json`，想恢复一个被我测试改动的审批档位。
改写用了：

```powershell
$j | ConvertTo-Json -Depth 12 | Set-Content $path -Encoding UTF8
```

**PowerShell 5.1 的 `-Encoding UTF8` 会写入 BOM**（`EF BB BF`）。
`serde_json` 不认 BOM，`from_slice` 直接失败；而 `data::read_json` 把解析失败
吞成「空名册」，于是：

- 侧栏 `0 Bot · 1 群`（两个 Bot 消失）
- 群显示「0 位成员」（成员 id 找不到对应 Bot）
- 设置 → Bot团队 `全部 Bot · 0`
- **不报任何错误**（`Roster.error` 没被填）

Rust 版和 TSX 版表现一致，因为问题在数据层，不在界面。

## 怎么发现的

先以为是自己的 UI 代码 bug，排查到 `conversations()` 序列化、`select_bot` 时序。
直到用 **Rust 原版界面**（不走 NSH）看到同样现象，才把问题定位到数据层。
然后检查文件字节头，发现 BOM。

## 修复

```powershell
$raw = [IO.File]::ReadAllText($path)          # 读进来会保留 BOM 字符
$raw = $raw.TrimStart([char]0xFEFF)           # 去掉
$utf8 = New-Object System.Text.UTF8Encoding($false)   # 不带 BOM
[IO.File]::WriteAllText($path, $raw, $utf8)
```

## 教训

1. **绝不用 PowerShell 改写用户的数据文件**。验图只应读，不应写。
2. 如果必须写 JSON，用不带 BOM 的 `UTF8Encoding($false)`，或让程序自己写
   （`data::set_bot_flags` 等已有原子写）。
3. **`serde` 对 BOM 不容错**，而解析失败被吞成空值是这类故障的放大器：
   界面看起来「数据没了」，实际是「解析失败但没报错」。
4. 判断「是 UI bug 还是数据 bug」最快的办法：**用另一套界面（这里是 Rust 原版）
   看同一份数据**。两边都异常 → 数据层。

## 后续建议

`data::read_json` 在解析失败时应该把错误暴露到 UI（目前部分路径会填
`Roster.error`，但这次没显示）。这属于产品侧改进，不在本次迁移范围。
