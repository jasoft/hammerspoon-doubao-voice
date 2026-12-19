-- ============================================
-- MouseButtonToKey Spoon
-- 在指定 App 处于前台时，把鼠标中键/侧键映射成键盘按键。
--
-- 典型用途：杀戮尖塔 2 里把鼠标中键映射成 E（结束回合）。
--
-- 为什么不用 Karabiner：
--   这只 VXE 高回报率鼠标在 Karabiner 里被显式 ignore（否则 DriverKit
--   虚拟指针层会丢帧卡顿），被忽略的设备其事件根本不会进入 Karabiner
--   的规则引擎，所以 Karabiner 侧的 pointing_button 规则永远不会命中。
--   Hammerspoon 的 eventtap 在 App 层做拦截，不经过 Karabiner 的虚拟指针
--   层，因此既不影响鼠标流畅度，也能只对某个 App 生效。
--
-- 主要坑（改代码前先读）：
--   1. CGEvent 的 mouseEventButtonNumber 是 0 起算：
--       0 = 左键(primary) / 1 = 右键(secondary) / 2 = 中键(middle)
--      其它侧键从 3 开始。Mac Mouse Fix 等软件界面里的 "button 3" 指的是
--      中键，和这里的 2 是同一个键，别混。
--   2. 只吞掉 mouseDown 不吞 mouseUp，会让 App 收到一个没有起点的抬起
--      事件，某些程序会出现卡住拖拽之类的怪现象；因此 down/up 必须成对
--      吞掉，并用状态位记录“这次的 down 是我们吞的”。
--   3. 不要监听 otherMouseDragged，否则按住中键拖动会疯狂连发按键。
--   4. 用 bundleID 精确比较，Lucene/glob 风格的通配很容易误命中。
-- ============================================
local obj = {}
obj.__index = obj

-- Spoon 元信息
obj.name = "MouseButtonToKey"
obj.version = "1.0"
obj.author = "weiwang"
obj.homepage = "https://github.com/jasoft/hammerspoon-doubao-voice"
obj.license = "MIT"

--- MouseButtonToKey.config
--- Variable
--- 配置表，start() 之前可覆盖：
---  * bindings - 绑定列表，每项形如
---      { bundleID = "com.megacrit.SlayTheSpire2", key = "e",
---        buttonNumber = 2, modifiers = {} }
---    其中 buttonNumber 省略时用 config.buttonNumber，modifiers 省略时用
---    config.modifiers，key 为必填的 hs.keycodes 名称。
---  * buttonNumber - 默认鼠标键编号（0 起算，2 = 中键）
---  * modifiers - 默认随按键一起按下的修饰键，如 { "cmd" }
---  * enabled - 总开关，false 时完全不拦截
obj.config = {
    bindings = {},
    buttonNumber = 2,
    modifiers = {},
    enabled = true,
}

local log = hs.logger.new(obj.name, "info")
obj.logger = log

-- 记录“当前正处于被我们吞掉状态的鼠标键”，用于配对吞掉 mouseUp。
-- 只在单键按住期间有效，松开即清空。
obj._pressedButton = nil

-- 便于调试/自测：累计命中次数与最后一次发出的按键
obj.sentCount = 0
obj.lastSent = nil

--- MouseButtonToKey:_frontmostBundleID()
--- Method
--- 取当前最前台 App 的 bundle id，取不到返回 nil。
--- 鼠标按键事件频率很低（只在按下/抬起时触发），所以这里不做缓存。
function obj:_frontmostBundleID()
    local app = hs.application.frontmostApplication()
    if not app then return nil end
    return app:bundleID()
end

--- MouseButtonToKey:_matchBinding(buttonNumber, bundleID)
--- Method
--- 在当前前台 App 下查找匹配该鼠标键的绑定。
function obj:_matchBinding(buttonNumber, bundleID)
    if not bundleID then return nil end
    for _, b in ipairs(self.config.bindings) do
        local wantButton = b.buttonNumber or self.config.buttonNumber
        if wantButton == buttonNumber and b.bundleID == bundleID then
            return b
        end
    end
    return nil
end

--- MouseButtonToKey:_sendKey(binding)
--- Method
--- 发出一次完整的按下+抬起按键。用 keyStroke 而不是单独的 keyDown，
--- 避免只发按下导致目标 App 认为按键一直处于按住状态。
function obj:_sendKey(binding)
    local modifiers = binding.modifiers or self.config.modifiers or {}
    hs.eventtap.keyStroke(modifiers, binding.key, 0)
    self.sentCount = self.sentCount + 1
    self.lastSent = binding.key
    log.df("命中：按钮 %d -> %s（前台 %s）",
        binding.buttonNumber or self.config.buttonNumber,
        binding.key, tostring(binding.bundleID))
end

--- MouseButtonToKey:_handleEvent(event)
--- Method
--- eventtap 回调。返回 true 表示吞掉该事件，不交给目标 App。
function obj:_handleEvent(event)
    if not self.config.enabled then return false end

    local etype = event:getType()
    local buttonNumber = event:getProperty(
        hs.eventtap.event.properties.mouseEventButtonNumber)

    -- 抬起阶段：只有当初吞过对应的按下事件时才继续吞，
    -- 否则会误伤在别的 App 里按下的鼠标键（例如切 App 期间松开）。
    if etype == hs.eventtap.event.types.otherMouseUp then
        if self._pressedButton == buttonNumber then
            self._pressedButton = nil
            return true
        end
        return false
    end

    if etype ~= hs.eventtap.event.types.otherMouseDown then
        return false
    end

    local binding = self:_matchBinding(buttonNumber, self:_frontmostBundleID())
    if not binding then return false end

    self._pressedButton = buttonNumber
    self:_sendKey(binding)
    -- 吞掉原始点击，避免游戏同时收到一次中键
    return true
end

--- MouseButtonToKey:start()
--- Method
--- 安装并启动 eventtap。重复调用是安全的（会先停掉旧的 tap）。
function obj:start()
    if self._tap then
        self._tap:stop()
        self._tap = nil
    end

    self._tap = hs.eventtap.new({
        hs.eventtap.event.types.otherMouseDown,
        hs.eventtap.event.types.otherMouseUp,
    }, function(event)
        -- 回调里出错会让整个 tap 静默失效，这里兜一层并记录
        local ok, consumed = pcall(self._handleEvent, self, event)
        if not ok then
            log.ef("处理鼠标事件失败: %s", tostring(consumed))
            return false
        end
        return consumed
    end)
    self._tap:start()

    local names = {}
    for _, b in ipairs(self.config.bindings) do
        table.insert(names, string.format("%s:%s", tostring(b.bundleID), tostring(b.key)))
    end
    log.i("已启动，绑定 %d 条（%s）", #self.config.bindings, table.concat(names, ", "))
    return self
end

--- MouseButtonToKey:stop()
--- Method
--- 停止拦截。用于临时恢复鼠标键的原始行为。
function obj:stop()
    if self._tap then
        self._tap:stop()
        self._tap = nil
    end
    self._pressedButton = nil
    log.i("已停止")
    return self
end

return obj
