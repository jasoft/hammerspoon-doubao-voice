# MouseButtonToKey.spoon

在指定 App 前台时，把鼠标中键/侧键映射成键盘按键。

## 为什么需要它

VXE R1SE+ 这类 1000Hz 回报率鼠标如果让 Karabiner 接管指针事件，会因 DriverKit 虚拟指针层承载不住而严重丢帧卡顿，所以 `~/.config/karabiner/karabiner.json` 里把它的 pointing device 设成了 `ignore: true`。

被 ignore 的设备事件不会进入 Karabiner 规则引擎，因此 Karabiner 里那条 `Slay the Spire 2: Mouse button 3 to E` 规则实际永远不会命中。本 Spoon 改在 Hammerspoon 的 App 层拦截，不碰 Karabiner 的虚拟指针层。

## 用法

```lua
local spoon = hs.loadSpoon("MouseButtonToKey")
spoon.config.bindings = {
    -- 杀戮尖塔 2 里按鼠标中键 = E（结束回合）
    { bundleID = "com.megacrit.SlayTheSpire2", key = "e" },
}
spoon:start()
```

## 配置项

| 字段 | 说明 |
| --- | --- |
| `bindings[].bundleID` | 精确匹配的前台 App bundle id，无通配 |
| `bindings[].key` | `hs.keycodes` 键名，如 `e`、`f13` |
| `bindings[].buttonNumber` | 鼠标键编号，0 起算：`2` 是中键；省略则用 `config.buttonNumber` |
| `bindings[].modifiers` | 随按键一起按下的修饰键，如 `{ "cmd" }` |
| `config.enabled` | 总开关 |

**注意**：CGEvent 的按钮编号是 0 起算的（0 左键 / 1 右键 / 2 中键），Mac Mouse Fix 界面里说的 "button 3" 就是这里的 `2`。

## 实现要点

- 必须成对吞掉 `otherMouseDown` / `otherMouseUp`，只吞按下会让目标 App 收到没有起点的抬起事件。
- 不监听 `otherMouseDragged`，否则按住中键拖动会连发按键。
- 只在按下时发一次完整 `keyStroke`（按下+抬起），避免按键卡在按住状态。
