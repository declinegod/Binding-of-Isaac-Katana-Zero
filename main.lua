-- 热重载安全清理：若先前实例仍残留回调，先显式清理并保留当前对局的柯罗诺斯/飞刀进度
if _G._KatanaZeroActiveMod and _G._KatanaZeroRegisteredCallbacks then
    for _, entry in ipairs(_G._KatanaZeroRegisteredCallbacks) do
        _G._KatanaZeroActiveMod:RemoveCallback(entry[1], entry[2])
    end
end

local mod = RegisterMod("Katana ZERO - Zero", 1)
local registeredCallbacks = {}
local _rawAddCallback = mod.AddCallback
function mod:AddCallback(callbackId, fn, param)
    table.insert(registeredCallbacks, { callbackId, fn })
    _rawAddCallback(self, callbackId, fn, param)
end
_G._KatanaZeroActiveMod = mod
_G._KatanaZeroRegisteredCallbacks = registeredCallbacks

local game = Game()
local sfx = SFXManager()

-- ============================================================================
-- 可调参数接口（所有手感参数集中在此，修改后控制台输入 luamod katana_zero_mod 即可热重载）
-- 注：以撒逻辑帧率为 30 帧 = 1 秒；地图 1 格地砖宽度 = 40 像素（世界坐标）
-- ============================================================================
local CONFIG = {
    -- 1. 鼠标输入与瞄准参数
    INPUT = {
        MOUSE_BUTTON = 0,            -- 攻击鼠标按键：0 = 左键，1 = 右键，2 = 中键
        ALLOW_HOLD_TO_ATTACK = false,-- false = 单次点按挥一刀（武士零原版手感）；true = 按住连续挥刀
        INPUT_BUFFER_FRAMES = 5,     -- 预输入缓冲帧数：冷却快结束前提前点击可自动衔接下一刀（0 = 关闭）
        AIM_ORIGIN_Y_OFFSET = -14,   -- 瞄准起点相对角色脚底的 Y 偏移（与刀光旋转中心一致）
    },

    -- 2. 武士刀扇形几何、固有射速修正与射程张角曲线（圆心固定在角色自身，预留多向弹兼容）
    SLASH = {
        -- 零号固有初始射速修正（乘法，直接体现在左侧面板射速上；面板数字即严格等于每秒可挥刀次数，不设额外上下限）
        -- 开局 2.73 × 0.75 ≈ 2.05 刀/秒（14.7 帧），常规满射速 5.00 × 0.75 = 3.75 刀/秒（8.0 帧）
        INNATE_TEARS_MULT = 0.75,

        ACTIVE_HIT_FRAMES = 5,       -- 砍怪与场景交互的有效判定帧数
        HIT_RADIUS = 70,             -- 基础扇形半径（像素；受角色体型与泪弹尺寸放大）
        CLOSE_GRACE_RADIUS = 22,     -- 贴身保底命中半径（此距离内无视扇形张角，防止贴脸漏判）

        -- 角色体型（SpriteScale）与泪弹尺寸（TearScale）缩放判定与刀光
        SIZE_SCALES_RADIUS = true,   -- true = 体型与泪弹尺寸缩放武士刀半径与居合斩宽
        ALLOW_SHRINK_BELOW_BASE = true, -- true = 允许豆奶/杏仁奶/冥王星/缩小药丸按比例缩小刀光，最低保底至 MIN_SIZE_MULT
        MIN_SIZE_MULT = 0.5,         -- 最小尺寸保底倍率（初始尺寸的二分之一 = 0.50）
        MAX_SIZE_MULT = 2.60,        -- 叠加巨型蘑菇/独眼巨人/变大药丸时的最大尺寸倍率上限
        HEAVY_SWING_SHAKE_THRESHOLD = 1.65, -- 尺寸倍率达到此阈值（如独眼巨人/大蘑菇）时挥刀附带沉重震屏与低沉音高
        HEAVY_SWING_SHAKE_FRAMES = 2,       -- 巨型重刀挥击的轻微震屏帧数（0 = 关闭）

        RANGE_SCALES_ARC = true,     -- true = 射程决定扇形张角；false = 固定使用 BASE_ARC_DEGREES
        BASE_TEAR_RANGE = 260.0,     -- 原版初始射程（面板 6.50 × 40 = 260 像素）
        BASE_ARC_DEGREES = 60.0,     -- 初始射程对应的扇形开合角度（度）
        RANGE_ARC_GAIN = 135.0,      -- 射程增长时的平方根角度增益系数
        MIN_ARC_DEGREES = 45.0,      -- 低射程时的最小扇形角度下限（度）
        MAX_ARC_DEGREES = 180.0,     -- 高射程时的最大扇形角度上限（度，半圆封顶）
    },

    -- 3. 伤害、击退与音效
    COMBAT = {
        DAMAGE_MODE = "SCALED",      -- "SCALED" = 角色面板伤害 × 倍率 + 固定值；"FLAT" = 纯固定伤害
        DAMAGE_MULT = 1.6,           -- 面板伤害倍率（伤害修正）
        FLAT_DAMAGE = 0.0,           -- 额外固定伤害（或 FLAT 模式下的固定伤害数值）
        KNOCKBACK_SPEED = 7.5,       -- 砍中敌人时的击退初速度

        SWING_SFX_VOLUME = 0.75,     -- 挥刀音效音量
        SWING_PITCH_BASE = 1.35,     -- 挥刀音效基础音高
        SWING_PITCH_ALT = 0.08,      -- 正反手挥刀音高交替浮动值
        HIT_SFX_VOLUME = 0.7,        -- 砍中肉体音效音量
        HIT_SFX_PITCH = 1.2,         -- 砍中肉体音效音高
    },

    -- 4. 武士刀弹反参数
    PARRY = {
        ENABLED = true,              -- 是否启用弹反机制
        PARRY_ACTIVE_FRAMES = 3,     -- 弹反独立判定短窗口（仅出刀前 N 帧可弹反，短于砍怪窗口以防无脑连点）
        RADIUS_BONUS = 6,            -- 弹反判定半径微调补偿（像素）
        RESET_COOLDOWN_ON_PARRY = true, -- 弹反成功是否立即重置挥刀冷却（支持连续弹刀）

        -- 弹反伤害公式：子弹真实半心数(1/2/...) × 玩家实际挥刀伤害 × DAMAGE_REDUCTION
        DAMAGE_REDUCTION = 0.75,     -- 固定削减系数
        USE_REAL_HEART_DAMAGE = true,-- true = 子宫层及以上/精英怪子弹至少按整心(2)算；false = 纯读 proj.Damage
        ENABLE_MULTI_HIT_DECAY = false, -- 预留：同刀弹反多颗散弹打同一目标的递减开关（默认 false 不衰减）
        MULTI_HIT_DECAY_FACTOR = 0.5,-- 开启衰减时每多一颗子弹的伤害乘数

        -- 弹反飞行物理（洗净原轨迹、零重力、统一飞越岩石/大便/沟壑、单体命中）
        DEFLECT_SPEED = 26.0,        -- 弹反子弹直线飞行速度（像素/帧）
        DEFLECT_FLIGHT_HEIGHT = -23, -- 弹反后恒定平飞高度（-23 为标准胸口高度）
        DEFLECT_MAX_LIFETIME = 180,  -- 弹反子弹最长存活帧数（防止极端情况滞留）

        -- 抛射泪弹永久识别阈值（复刻探窟帽对高空/抛射弹的识别逻辑，命中任一条件则全程禁止弹反）
        BLOCK_LOBBED_PROJECTILES = true,
        LOB_UPWARD_SPEED_THRESHOLD = -6.0,  -- FallingSpeed <= 此值：存在明显向上抛射初速（如萌死戳/绿吐弹）
        LOB_DOWNWARD_SPEED_THRESHOLD = 8.0, -- FallingSpeed >= 此值：从天花板/高空高速垂直砸落（落石/天降雨滴）
        LOB_GRAVITY_THRESHOLD = 0.40,       -- FallingAccel >= 此值：抛射级高重力加速度
        LOB_HEIGHT_THRESHOLD = -85.0,       -- Height <= 此值：飞行高度达到真正的高抛弧顶或天花板生成高度
        DEBUG_LOG_BLOCKED_PARRY = false,    -- 调试开关：挥刀扫到被拦截的子弹时在控制台打印其物理参数

        -- 弹反视听与震屏反馈
        SCREEN_SHAKE_FRAMES = 3,     -- 粗硫磺火级别的轻微震屏帧数（0 = 关闭）
        PARRY_SFX_VOLUME = 0.85,     -- 打铁音效音量
        PARRY_SFX_PITCH = 1.65,      -- 打铁音效音高
        SPAWN_PARRY_SPARK = true,    -- 弹反瞬间是否生成青白色火花特效
    },

    -- 5. 敌弹加速参数（零号在场时生效，跳过抛射弹，精确同步重力以维持原版落地射程）
    ENEMY_BULLET = {
        ENABLED = true,              -- 是否启用平飞敌弹加速
        SPEED_MULT = 2.5,            -- 平飞敌弹基础加速倍率
        MAX_SPEED = 35.0,            -- 加速后的最高速度封顶（像素/帧；原生速度已超上限的子弹不降速）
        MIN_SPEED_FLOOR = 14.0,      -- 慢弹提底速度下限（防止前几层慢速敌弹加速后依然偏慢；设 0 可关闭）
        MIN_LAUNCH_SPEED = 0.5,      -- 低于此初速视为滞留弹（如 STASIS），待起飞获得初速后再加速
        PRESERVE_VANILLA_RANGE = true, -- true = 同步缩放 FallingSpeed(×k) 与净重力(×k²)，严格保持原版落地射程
        DEBUG_LOG_SPEED = false,     -- 调试开关：控制台打印每颗平飞敌弹加速前后的速度、倍率与重力
    },

    -- 6. 柯罗诺斯（全局 1:1 同步子弹时间，按住 Shift 生效，不占用 Q 键卡牌/胶囊槽）
    CHRONOS = {
        ENABLED = true,
        HOLD_KEY = Keyboard.KEY_LEFT_SHIFT or 340, -- 按住激活键位（默认左 Shift，可在配置里修改为任意 Keyboard 键值）
        ALT_HOLD_KEY = nil,          -- 可选第二按键（例如 Keyboard.KEY_RIGHT_SHIFT，默认 nil 关闭）

        -- 容量与消耗（每层开始自动回满，清理房间不补充；零启动成本）
        BASE_CAPACITY_SECONDS = 60.0, -- 固定初始能量槽容量（现实秒数，当前 1 分钟先试手感）
        CAPACITY_PER_LEVEL_SECONDS = 0.0, -- 预留：每升一级增加的容量秒数（当前先固定容量设为 0.0，随时可调大）
        START_COST_SECONDS = 0.0,    -- 每次开启的瞬时启动成本（秒，0.0 = 零启动成本）
        LOW_ENERGY_WARNING_SECONDS = 2.0, -- 剩余电量低于此秒数时，在角色脚下显示闪烁低电量警告图标

        -- 等级与时间倍率（开局极慢笨重消耗大 -> 升级逐步调校至轻松反应的黄金上限）
        XP_PER_LEVEL = 2,            -- 每升一级所需的电池升级经验
        LEVEL_TIME_SCALES = {        -- Lv.1 ~ Lv.5 对应的全局时间流速倍率
            0.12,                    -- Lv.1（刚开局：约 1/8 速，需等子弹慢爬进范围）
            0.18,                    -- Lv.2
            0.24,                    -- Lv.3
            0.30,                    -- Lv.4
            0.35,                    -- Lv.5 MAX（黄金反应上限，主力快弹降回原版舒适弹速）
        },

        -- 电池充能、升级经验与商店售价
        SHOP_BATTERY_PRICE = 7,      -- 零号游玩时，商店普通电池的基础售价（硬币）
        MICRO_BATTERY_ENERGY_PCT = 0.35,  -- 小电池回复能量比例（35%）
        MICRO_BATTERY_XP = 0,             -- 小电池不加经验
        NORMAL_BATTERY_ENERGY_PCT = 1.0,  -- 普通电池直接回满能量槽（100%）
        NORMAL_BATTERY_XP = 2,            -- 普通电池直接升 1 级（+2 经验）
        MEGA_BATTERY_ENERGY_PCT = 1.0,    -- 巨型电池回满能量槽（100%）
        MEGA_BATTERY_XP = 4,              -- 巨型电池连升 2 级（+4 经验）
        GOLDEN_BATTERY_ENERGY_PCT = 1.0,  -- 金电池回满能量槽（100%）
        GOLDEN_BATTERY_XP = 4,            -- 金电池连升 2 级（+4 经验）

        -- 敌人速度同步压制参考基准（搭配 BrokenWatchState(1) 的 ~0.75x 实现接近 1:1 同步慢动作，松手瞬间零残留）
        NPC_SLOW_BASELINE = 0.75,

        -- 分层压暗视觉效果（敌人、零号与 UI 保持 100% 原亮度不压暗）
        DIM_WORLD = true,            -- 是否启用柯罗诺斯分层压暗
        DIM_FLOOR_WALL_BRIGHTNESS = 0.20, -- 地板与墙壁亮度（0.20 = 调暗 80%）
        DIM_OBSTACLE_BRIGHTNESS = 0.50,   -- 沟壑、石头、大便、尖刺、TNT 等障碍物亮度（0.50 = 调暗 50%）
        DIM_OTHER_BRIGHTNESS = 0.20,      -- 其他未提及物体（掉落物、门、装饰、火堆、地面特效等）亮度（0.20 = 调暗 80%）
        DIM_PROJECTILES = false,          -- 子弹默认保持 100% 亮度以便弹反阅读（如需也调暗 80% 可改为 true）

        -- 视觉滤镜、音效与右下角 HUD 微调
        TINT_ALPHA = 0.0,            -- 全屏滤镜默认 0.0，确保敌人与零号亮度完全不变（可按需调大）
        HUD_OFFSET_X = 0,            -- 右下角 HUD 水平偏移微调
        HUD_OFFSET_Y = 0,            -- 右下角 HUD 垂直偏移微调
    },

    -- 7. 居合斩（短按左键平A，按住左键自动开柯罗诺斯瞄准，松手 1 帧瞬移闪现斩，代价 2 秒无法挥刀）
    IAIDO = {
        ENABLED = true,              -- 是否启用居合斩机制
        HOLD_THRESHOLD_SECONDS = 0.18, -- 按住左键超过此时长（秒）自动进入柯罗诺斯居合瞄准态
        MAX_RANGE = 180.0,           -- 最大瞬移射程（像素：4.5 格 = 180 像素）
        CANCEL_RADIUS = 22.0,        -- 瞄准时将光标收回到角色身边此半径内松手，安全取消居合
        DAMAGE_MULT = 2.5,           -- 居合伤害倍率（基于玩家实际挥刀伤害：实际挥刀伤害 × 2.5）
        PATH_HALF_WIDTH = 22.0,      -- 直线路径的斩击半宽（像素，与怪物 Size 相加判定）
        KNOCKBACK_SPEED = 6.0,       -- 居合斩中敌人时的击退力度
        POST_DASH_IFRAMES = 3,       -- 落地防擦伤无敌帧数（3 逻辑帧 = 0.10 秒）
        BRIMSTONE_DELAY_MULT = 3.0,  -- 居合后摇冷却倍率（与原版硫磺火一致：1/3 射速，即 (MaxFireDelay + 1) × 3 逻辑帧；初始 2.73 射速 ≈ 33 帧 = 1.10 秒）
        LOCKOUT_MIN_FRAMES = 1.0,    -- 居合后摇冷却下限（逻辑帧）

        -- 视觉与头侧虚空之喉红色蓄力圈参数（与原版普通蓄力圈位置一致，满圈随冷却递减直至消失）
        EXECUTE_HINT_ENABLED = true, -- 居合瞄准期间，路径上可被一刀斩杀的敌人实时标红提示
        BEAM_RENDER_FRAMES = 14,     -- 瞬移直线居合光痕持续渲染帧数（60Hz）
        SCREEN_SHAKE_FRAMES = 4,     -- 居合释放震屏帧数
        LOCKOUT_CHARGEBAR_ANM2 = "gfx/chargebar_maw.anm2", -- 原版虚空之喉红色蓄力圈贴图/动画
        LOCKOUT_CHARGEBAR_OFFSET_X = 19,  -- 相对角色屏幕坐标 X 偏移（正数向右，与原版普通蓄力圈一致）
        LOCKOUT_CHARGEBAR_OFFSET_Y = -24, -- 相对角色屏幕坐标 Y 偏移（负数向上，与原版普通蓄力圈一致）
        LOCKOUT_CHARGEBAR_SCALE = 1.0,    -- 蓄力圈缩放倍率
    },

    -- 8. 右键投掷物（基础穿透飞刀 + 切碎平飞弹 + 清房奖励 + 预留炸弹特效挂载架构）
    THROWABLE = {
        ENABLED = true,              -- 是否启用右键投掷物系统
        MOUSE_BUTTON = 1,            -- 投掷鼠标按键：1 = 右键（0 = 左键，2 = 中键）
        STARTING_COUNT = 1,          -- 开局初始自带数量
        MAX_COUNT = 99,              -- 携带数量上限（与金币/炸弹/钥匙一致）
        SMALL_ROOM_REWARD = 1,       -- 清理普通/窄房间奖励数量
        LARGE_ROOM_REWARD = 2,       -- 清理大房间（1x2 / 2x1 / 2x2 / L型）奖励数量

        COOLDOWN_FRAMES = 10,        -- 投掷防双击冷却（逻辑帧，10帧 ≈ 0.33秒，受柯罗诺斯 1:1 减速）
        DAMAGE_MULT = 1.8,           -- 伤害倍率（基于玩家实际挥刀伤害：实际挥刀伤害 × 此倍率）
        SPEED = 60.0,                -- 飞刀飞行速度（像素/帧，受柯罗诺斯 1:1 减速）
        HIT_RADIUS = 16.0,           -- 飞刀命中敌人与切碎平飞敌弹的碰撞半径（像素）
        KNOCKBACK_SPEED = 9.0,       -- 飞刀穿透敌人时的击退速度
        SLICE_FLAT_BULLETS = false,  -- 默认 false：飞刀与敌方子弹互不相干直接穿过（不再切碎挡子弹）
        MAX_LIFETIME = 120,          -- 最长存活逻辑帧数（兜底防滞留）

        -- 视觉、音效与右下角柯罗诺斯药瓶旁 HUD 微调
        RENDER_Y_OFFSET = -14,       -- 飞刀渲染高度偏移（对齐角色胸口）
        SPRITE_SCALE = 1.1,          -- 飞刀飞行贴图缩放倍率
        TRAIL_COUNT = 4,             -- 飞行残影拖尾段数
        THROW_SFX_VOLUME = 0.85,     -- 掷出音效音量
        THROW_SFX_PITCH = 1.55,      -- 掷出音效音高
        HUD_OFFSET_X = 0,            -- 飞刀 HUD（药瓶左侧）的 X 像素微调
        HUD_OFFSET_Y = 0,            -- 飞刀 HUD（药瓶左侧）的 Y 像素微调
    },

    -- 8. 场景交互与隔空拾取参数（参考遗骸骨棒）
    INTERACTION = {
        HIT_POOP = true,             -- 是否可劈砍大便（GridEntityPoop）
        POOP_HURT_DAMAGE = 4,        -- 单刀对大便造成的耐久伤害（4 = 一刀直接劈碎）

        HIT_FIREPLACE = true,        -- 是否可劈砍火堆（普通火/红火/矿洞移动火）
        ALLOW_BLUE_PURPLE_FIRE = false, -- 是否允许用刀直接劈灭蓝火/紫火（默认 false；镜世界白火永远受保护）
        ONE_HIT_FIREPLACE = true,    -- true = 绕过火堆单次扣血上限限制，强制一刀直接劈灭并正常触发掉落
        FIREPLACE_DAMAGE = 10.0,     -- 单刀对实体火堆伤害（当 ONE_HIT_FIREPLACE = false 时生效）

        HIT_TNT = true,              -- 是否可劈砍 TNT 桶（含固定网格 TNT 与可推动 TNT）
        TNT_HURT_DAMAGE = 4,         -- 单刀对固定 TNT 造成的耐久伤害（4 = 一刀直接引爆）
        MOVABLE_TNT_DAMAGE = 10.0,   -- 单刀对可推动 TNT 的伤害（10.0 = 一刀直接引爆）

        HIT_BOMB = true,             -- 是否可挥刀拍飞所有未引爆的活体炸弹（普通/追踪/金即爆炸弹、玩家放置炸弹等）
        BOMB_KNOCKBACK_SPEED = 15.5, -- 挥刀拍飞活体炸弹的初速度（像素/帧，受柯罗诺斯 1:1 减速）
        BOMB_KNOCKBACK_FREE_FRAMES = 14.0, -- 拍飞追踪即爆炸弹后免受柯罗诺斯追击限速截断的游戏帧数

        HIT_CHEST = true,            -- 是否可挥刀隔空敲开宝箱（普通箱/红箱/旧箱/木箱/幽灵箱，以及无伤开刺箱/拟态箱）
        OPEN_LOCKED_CHESTS = true,   -- 是否允许挥刀消耗钥匙开启金箱/永恒箱/巨型箱（与原版骨棒一致）

        TRINKET_MODE = "GRAB_ALWAYS", -- 地上饰品交互："GRAB_ALWAYS"=仿原版骨棒（空槽隔空拾取、满槽直接隔空替换）；"SMART"=满槽拍飞不误换；"PUSH_ONLY"=仅拍飞
        TRINKET_KNOCKBACK_SPEED = 8.5, -- 槽满或 PUSH_ONLY 模式下挥刀拍动地上饰品的初速度

        GRID_HITBOX_PADDING = 18,    -- 网格障碍物（40x40地砖）的体积半径补偿

        GRAB_PICKUPS = true,         -- 刀锋扫到基础掉落物时是否直接拾取
        ONLY_GRAB_USABLE_PICKUPS = true, -- true = 满红心时不强拉红心；电池则兼容柯罗诺斯缺电/未满级抓取
        PICKUP_RADIUS_BONUS = 4,     -- 刀锋拾取掉落物的额外半径补偿（像素）
        PICKUP_REGRAB_COOLDOWN = 25, -- 同一掉落物被抓过来但未消耗后的防重复触发冷却（帧）
    },

    -- 8. 零号专属地面移动曲线（武士零风格：爆发蹬地过冲 + 保速丝滑过弯 + 180° 急刹反冲 + 柔和急停）
    MOVEMENT = {
        ENABLED = true,              -- 是否启用零号专属移动手感曲线
        APPLY_WHEN_FLYING = false,   -- 获得飞行能力后是否依然生效（默认 false：仅限地面移动）

        -- 起步蹬地爆发与回落（60Hz 子帧）
        STARTUP_OVERSHOOT = 1.15,    -- 起步瞬间速度峰值倍率（高于巡航移速 15%，随后平滑回落至 1.00）
        STARTUP_BURST_FRAMES = 10,   -- 起步过冲平滑回落到 1.00 的持续子帧数（10 帧 ≈ 0.16s）
        STARTUP_ACCEL = 0.42,        -- 起步加速插值强度（越大越干脆，约 2~3 帧冲到峰值）

        -- 巡航与保速过弯（输入与当前速度夹角 <= TURNAROUND_COS 时不砍速，顺滑旋转方向）
        CRUISE_ACCEL = 0.28,         -- 巡航速率平滑贴合目标速度的插值强度
        TURN_STEER = 0.36,           -- 90°/斜向拐弯时的每子帧方向扭转权重（约 3~4 帧满速过弯不掉速）

        -- 180° 急折返（高反推平滑过零 + 反向小蹬地爆发）
        TURNAROUND_COS = -0.34,      -- 判定为急折返的夹角余弦阈值（-0.34 ≈ 110° 以上）
        TURNAROUND_ACCEL = 0.36,     -- 180° 急折返时的反向推力插值强度
        TURNAROUND_OVERSHOOT = 1.10, -- 急折返越过零速瞬间触发的反冲小爆发倍率
        TURNAROUND_BURST_FRAMES = 8, -- 急折返小爆发回落持续子帧数

        -- 松手柔和急停（约 6~7 子帧 ≈ 0.10s 稳停，既干练又不“断电卡死”）
        STOP_DECEL_MULT = 0.77,      -- 松开移动键时的每子帧减速乘数（原版滑步约 0.90，此前过硬为 0.58）
        STOP_SNAP_SPEED = 0.14,      -- 残余速度低于该阈值直接归零

        -- 起步/急折返脚底微尘视觉反馈
        SPAWN_FOOT_DUST = true,      -- 起步与 180° 急折返时在脚底刷出极淡小尘埃
        DUST_COOLDOWN_FRAMES = 14,   -- 脚底扬尘冷却（60Hz 子帧，防高频点按刷屏）
        DUST_SCALE = 0.32,           -- 脚底扬尘缩放尺寸
        DUST_ALPHA = 0.38,           -- 脚底扬尘透明度
    },

    -- 9. 程序化扫掠刀光与局内准星视觉参数
    VISUAL = {
        USE_PROCEDURAL_ARC = true,   -- true = 程序化60Hz动态扫掠刀弧（精确匹配60°~180°张角与半径）
        SLASH_RENDER_FRAMES = 12,    -- 单次刀光动画在 60Hz 下的持续渲染帧数（12帧 = 0.20秒）
        SLICE_COUNT = 22,            -- 程序化刀弧的径向切片分段数（越大弧面越丝滑）
        SWEEP_SPEED_MULT = 2.4,      -- 刀锋前沿扫过整个扇区的加速倍率（越大出刀感越快）
        TAIL_START_RATIO = 0.16,     -- 刀尾开始收束淡出的时间比例（0 ~ 0.5）
        SLASH_Y_OFFSET = -14,        -- 刀光旋转中心高度偏移（对齐角色胸口）
        SLASH_RADIUS_VISUAL_MULT = 1.0, -- 刀光视觉半径微调倍率（1.0 = 严格100%对齐物理判定半径 HIT_RADIUS）
        ALTERNATE_SWEEP = true,      -- 是否交替顺时针/逆时针正反手扫掠

        SHOW_CURSOR = true,          -- 是否绘制局内鼠标准星
        CURSOR_SCALE = 1.0,          -- 准星基础缩放倍率
        CURSOR_SLASH_POP_SCALE = 1.25,-- 挥刀瞬间准星轻微放大反馈倍率
        CURSOR_ALPHA = 0.92,         -- 准星不透明度（0 ~ 1）
    },

    -- 10. 第二类通用特效与状态兼容（左键武士刀平 A + 居合斩，按每次挥刀统一掷幸运）
    SYNERGY = {
        ENABLED = true,                 -- 是否启用第二类通用泪弹特效与状态兼容
        TINT_SLASH_ON_PROC = true,      -- 触发附魔/暴击特效时，刀光与居合光痕同步变色反馈
        FIRE_MIND_NO_SELF_DAMAGE = true,-- 火焰意志(c257)概率爆炸免对零号自伤
        EXPLOSIVO_NO_SELF_DAMAGE = true,-- 爆炸物(c401)粘性引爆免对零号自伤
        JACOBS_MAX_CHAINS = 4,          -- 雅各布天梯(c494)单次命中最多连锁电弧数
        JACOBS_CHAIN_RANGE = 170,       -- 雅各布天梯电弧搜敌半径（像素）
        JACOBS_DAMAGE_MULT = 0.5,       -- 雅各布天梯电弧伤害倍率（基于本次挥刀伤害）
        HOLY_LIGHT_DAMAGE_MULT = 3.0,   -- 圣光(c374)光柱伤害倍率（基于角色基础伤害）
        BOOGER_DURATION_SEC = 10.0,     -- 鼻窦炎(c459)粘性鼻屎持续秒数（受柯罗诺斯 1:1 减速）
        EXPLOSIVO_FUSE_SEC = 2.0,       -- 爆炸物(c401)粘性引爆秒数（受柯罗诺斯 1:1 减速）
        MUCOR_FUSE_SEC = 2.5,           -- 毛霉菌病(c553)孢子引爆秒数（受柯罗诺斯 1:1 减速）
        FLAME_LAUNCH_SPEED = 11.0,      -- 断魂椒(c495)/鸟眼椒(c616)发射火焰的初速度
    },

    -- 11. 多向弹与多重挥刀兼容（仅作用于左键武士刀平 A，不影响居合斩）
    MULTISHOT = {
        ENABLED = true,                 -- 是否启用多向弹同时挥多把刀
        MAX_BLADES = 8,                 -- 单次挥刀最多同时生成的刀光数量上限
        GAP_DEGREES = 0.0,              -- 发现重叠后均匀对称铺开时，相邻刀光间的额外缝隙（度，0 = 贴边不重合）
        BOOKWORM_CHANCE = 0.25,         -- 书虫套装触发额外一把刀的概率（原版 25%）
        EYE_SORE_CHANCE = 0.50,         -- 眼瘤(c558)触发随机方向额外 1~3 把刀的概率
    },

    -- 12. 分裂 / 溅射类兼容（寄生虫/柯吉猫的身体/复杂性骨折/泪血症/食泪症/血管炎/扁石/噗！）
    SPLIT = {
        ENABLED = true,                 -- 是否启用分裂与溅射类道具兼容（平 A 与居合斩均生效）
        DEFAULT_TEAR_VARIANT = TearVariant.BLOOD, -- 默认分裂出的泪弹贴图（TearVariant.BLOOD = 泪血症同款血泪）
        FORCE_BLOOD_VARIANT_ALL = false,-- true = 连复杂性骨折骨片与噗！眼球也强制改为血泪贴图；false = 保留各自特色贴图，其余默认血泪
        PARASITE_DMG_MULT = 0.5,        -- 寄生虫(c104)垂直分裂 2 颗血泪的伤害倍率
        CRICKET_BODY_DMG_MULT = 0.5,    -- 柯吉猫的身体(c224)四向分裂 4 颗血泪的伤害倍率
        FRACTURE_DMG_MULT = 0.5,        -- 复杂性骨折(c453)碎出 1~3 骨片的伤害倍率
        HAEMO_DMG_MULT = 0.5,           -- 泪血症(c531)抛物线爆裂 6~10 颗血泪的伤害倍率
        LACHRY_DMG_MULT = 0.75,         -- 食泪症(c532)可融合爆裂血泪的伤害倍率
        VASCULITIS_DMG_MULT = 1.0,      -- 血管炎(c657)击杀爆出 6~8 颗血泪的伤害倍率
        FLAT_STONE_SPLASH_MULT = 0.25,  -- 扁石(c540)挥击溅射与弹跳伤害倍率
        POP_DMG_MULT = 0.65,            -- 噗！(c529)悬浮弹跳眼球的伤害倍率
    },
}

-- 暴露配置表到全局，方便控制台实时调参（如：lua KatanaZeroConfig.CHRONOS.BASE_CAPACITY_SECONDS = 10）
KatanaZeroConfig = CONFIG

-- ============================================================================
-- 内部状态与贴图加载
-- ============================================================================
local ZERO_TYPE = Isaac.GetPlayerTypeByName("Zero", false)

local sliceSprite = Sprite()
sliceSprite:Load("gfx/effects/katana_slice.anm2", true)
sliceSprite:Play("Idle", true)

local fallbackSlashSprite = Sprite()
fallbackSlashSprite:Load("gfx/effects/katana_slash.anm2", true)

local cursorSprite = Sprite()
cursorSprite:Load("gfx/effects/katana_cursor.anm2", true)
cursorSprite:Play("Idle", true)

local chronosVialSprite = Sprite()
chronosVialSprite:Load("gfx/effects/chronos_vial.anm2", true)
chronosVialSprite:Play("Idle", true)

local chronosLowWarnSprite = Sprite()
chronosLowWarnSprite:Load("gfx/effects/chronos_low_warn.anm2", true)
chronosLowWarnSprite:Play("Idle", true)

local chronosPixelSprite = Sprite()
chronosPixelSprite:Load("gfx/effects/chronos_pixel.anm2", true)
chronosPixelSprite:Play("Idle", true)

local kunaiSprite = Sprite()
kunaiSprite:Load("gfx/effects/katana_kunai.anm2", true)
kunaiSprite:Play("Idle", true)

local throwableHudSprite = Sprite()
throwableHudSprite:Load("gfx/effects/throwable_hud_icon.anm2", true)
throwableHudSprite:Play("Idle", true)

-- 加载以撒原版金币/炸弹/钥匙同款粗体描边像素字体
local hudCounterFont = Font()
hudCounterFont:Load("font/pftempestasevencondensed.fnt")

-- 60Hz 渲染层采样鼠标左/右键点击，防止快速点按在 30Hz 逻辑帧之间漏判
local wasMouseDown = false
local latchedClick = false
local wasRightMouseDown = false
local latchedRightClick = false

-- 全局挥刀序列号
local globalSlashSeq = 0

-- 柯罗诺斯全局运行时状态（跨房间/退回主菜单继续游戏可存档保留）
local chronos = {
    active = false,
    level = 1,
    xp = 0,
    energy = CONFIG.CHRONOS.BASE_CAPACITY_SECONDS, -- 单位：现实秒数
    levelUpToastFrames = 0,
    levelUpToastText = "",
    renderClock = 0,
}

-- 右键投掷物运行时状态（数量跨层/存读档保留；飞行中的飞刀切房间自动清空）
local throwableState = {
    count = CONFIG.THROWABLE.STARTING_COUNT,
    cooldown = 0.0,
    activeList = {},
    gainFlashFrames = 0, -- 刚清房获得投掷物时，左上角数字短暂高亮反馈
}

-- 预留：炸弹特效联动钩子表（下一阶段只需往这 4 个钩子里挂载各炸弹道具特效，零重构）
-- 每个钩子可挂载若干回调 fn(knife, ...)，knife 内已携带发射瞬间快照的 knife.bombFlags 与 knife.owner
local THROWABLE_BOMB_HOOKS = {
    OnThrow = {},     -- fn(knife, player)
    OnFlyTick = {},   -- fn(knife, timeScale)
    OnHitEnemy = {},  -- fn(knife, enemy, player)
    OnHitWall = {},   -- fn(knife, player)
}

-- 调试覆写表（供控制台 kz 命令精准设置无上限射速、泪弹尺寸与角色体型）
local debugOverrides = {
    tears = nil,      -- 精准面板射速（发/秒，0.1 ~ 120.0，在 MC_EVALUATE_CACHE 中直接写入 MaxFireDelay，完全突破 5.00 软上限）
    tearScale = nil,  -- 精准泪弹尺寸归一化倍率（1.0 = 初始标准泪弹尺寸 1.015；仍受 MIN_SIZE_MULT / MAX_SIZE_MULT 钳位以便实测上下限）
    bodyScale = nil,  -- 精准角色体型倍率（SpriteScale）
    pendingCacheFlags = 0, -- 延迟到下一逻辑帧在 OnPeffectUpdate 中安全刷新 EvaluateItems，避免在控制台回调中重入
}

-- 暴露运行时状态与钩子表，方便控制台调试或后续扩展（如 lua KatanaZeroThrowables.count = 10）
KatanaZeroChronos = chronos
KatanaZeroThrowables = throwableState
KatanaZeroThrowableHooks = THROWABLE_BOMB_HOOKS
KatanaZeroDebug = debugOverrides

-- ============================================================================
-- 基础工具函数
-- ============================================================================
local function IsZero(player)
    if player == nil then
        return false
    end
    if ZERO_TYPE ~= -1 and player:GetPlayerType() == ZERO_TYPE then
        return true
    end
    return player:GetName() == "Zero"
end

local function HasZeroInRun()
    for i = 0, game:GetNumPlayers() - 1 do
        if IsZero(Isaac.GetPlayer(i)) then
            return true
        end
    end
    return false
end

local function GetZeroData(player)
    local data = player:GetData()
    if not data.KatanaZero then
        data.KatanaZero = {
            slashCooldown = 0.0,
            inputBufferLeft = 0,
            hitFramesLeft = 0.0,
            parryFramesLeft = 0.0,
            slashId = 0,
            slashDirs = { Vector(1, 0) }, -- 数组结构：预留未来多向弹兼容
            slashArc = CONFIG.SLASH.BASE_ARC_DEGREES,
            slashRadius = CONFIG.SLASH.HIT_RADIUS,
            slashParity = 1,
            hitEntities = {},
            hitGrids = {},
            visualSlashes = {},
            multiHitTracker = {},

            -- 居合斩状态
            iaidoArmed = false,
            iaidoHoldRenderFrames = 0,
            iaidoAiming = false,
            iaidoAimDir = Vector(1, 0),
            iaidoTargetPos = player.Position,
            iaidoCancel = true,
            iaidoLockout = 0.0,       -- 剩余无法挥刀逻辑帧（按原版硫磺火攻速公式计算，按游戏时间 1:1 倒计时）
            iaidoLockoutTotal = 33.0, -- 本次居合启动时快照的总后摇逻辑帧（供红色蓄力圈从满递减至 0）
            iaidoChargeBarSprite = nil, -- 虚空之喉红色蓄力圈独立 Sprite 实例
            iaidoChargeDisappearing = false, -- 后摇结束瞬间播放原版 Disappear 消失动画
            iaidoDisappearAccum = 0.0, -- 60Hz -> 30Hz 步进累加器
            iaidoPostIframes = 0,     -- 落地 0.1s（3 帧）防擦伤无敌
            iaidoPendingDash = nil,   -- 松开左键后待执行的瞬移斩指令
            iaidoPreviewSizeMult = 1.0, -- 居合瞄准瞬间快照的尺寸倍率（供斩杀提示判定宽与实际居合严格一致）
            iaidoVisuals = {},        -- 直线居合光痕与起点残影渲染队列
            kzSuppressChestSpikeDmg = false, -- 挥刀隔空开刺箱/拟态箱时的瞬时防刺伤护盾
            kzSuppressSelfExplosionDmg = false, -- 火焰意志/爆炸物安全爆炸时的瞬时防自伤护盾
            slashSwing = nil,         -- 本次挥刀统一掷出的第二类特效/暴击快照
            eyeOfGreedCount = 0,      -- 贪婪的眼睛(c450) 20 次挥刀计数

            -- 武士零移动曲线状态（60Hz 子帧）
            movBurstFrames = 0.0,     -- 当前起步/折返爆发剩余子帧
            movBurstTotal = 10.0,     -- 本次爆发总子帧
            movBurstPeak = 1.0,       -- 本次爆发峰值倍率（1.15 或 1.10）
            movWasMoving = false,     -- 上一子帧是否处于按键移动态
            movWasReversing = false,  -- 上一子帧是否正处于 180° 反向制动段
            movDustCooldown = 0,      -- 脚底扬尘冷却子帧
        }
    else
        -- 兼容局内热重载：补全旧数据表中可能缺少的新增字段，防止出现 nil
        local kz = data.KatanaZero
        if kz.iaidoPreviewSizeMult == nil then kz.iaidoPreviewSizeMult = 1.0 end
        if kz.iaidoLockout == nil then kz.iaidoLockout = 0.0 end
        if kz.iaidoLockoutTotal == nil then kz.iaidoLockoutTotal = 33.0 end
        if kz.iaidoChargeDisappearing == nil then kz.iaidoChargeDisappearing = false end
        if kz.iaidoDisappearAccum == nil then kz.iaidoDisappearAccum = 0.0 end
        if kz.iaidoPostIframes == nil then kz.iaidoPostIframes = 0 end
        if kz.iaidoVisuals == nil then kz.iaidoVisuals = {} end
        if kz.eyeOfGreedCount == nil then kz.eyeOfGreedCount = 0 end
        if kz.slashDirs == nil then kz.slashDirs = { Vector(1, 0) } end
        if kz.movBurstFrames == nil then kz.movBurstFrames = 0.0 end
        if kz.movBurstTotal == nil then kz.movBurstTotal = 10.0 end
        if kz.movBurstPeak == nil then kz.movBurstPeak = 1.0 end
        if kz.movWasMoving == nil then kz.movWasMoving = false end
        if kz.movWasReversing == nil then kz.movWasReversing = false end
        if kz.movDustCooldown == nil then kz.movDustCooldown = 0 end
    end
    return data.KatanaZero
end

-- ============================================================================
-- 柯罗诺斯核心计算与状态切换
-- ============================================================================
local function GetChronosMaxLevel()
    return math.max(1, #CONFIG.CHRONOS.LEVEL_TIME_SCALES)
end

local function GetChronosMaxCapacity()
    local cfg = CONFIG.CHRONOS
    return math.max(0.5, cfg.BASE_CAPACITY_SECONDS + (chronos.level - 1) * cfg.CAPACITY_PER_LEVEL_SECONDS)
end

local function GetChronosLevelTimeScale(level)
    local scales = CONFIG.CHRONOS.LEVEL_TIME_SCALES
    local idx = math.max(1, math.min(#scales, level or chronos.level))
    return scales[idx] or 0.35
end

-- 当前生效的全局时间流速（未开启时为 1.0，开启时为当前等级对应的 0.12 ~ 0.35）
local function GetCurrentGlobalTimeScale()
    if CONFIG.CHRONOS.ENABLED and chronos.active then
        return GetChronosLevelTimeScale(chronos.level)
    end
    return 1.0
end

-- 判断某种电池能提供多少能量比例与升级经验
local function GetBatteryChronosBenefits(subType)
    local cfg = CONFIG.CHRONOS
    if subType == 2 then -- BatterySubType.MICRO
        return cfg.MICRO_BATTERY_ENERGY_PCT, cfg.MICRO_BATTERY_XP
    elseif subType == 1 then -- BatterySubType.NORMAL
        return cfg.NORMAL_BATTERY_ENERGY_PCT, cfg.NORMAL_BATTERY_XP
    elseif subType == 3 then -- BatterySubType.MEGA
        return cfg.MEGA_BATTERY_ENERGY_PCT, cfg.MEGA_BATTERY_XP
    elseif subType == 4 then -- BatterySubType.GOLDEN
        return cfg.GOLDEN_BATTERY_ENERGY_PCT, cfg.GOLDEN_BATTERY_XP
    end
    return cfg.NORMAL_BATTERY_ENERGY_PCT, cfg.NORMAL_BATTERY_XP
end

-- 判断柯罗诺斯当前是否需要吃下这颗电池（缺电 OR [未满级且该电池提供经验]）
local function CanChronosUseBattery(subType)
    if not CONFIG.CHRONOS.ENABLED then
        return false
    end
    local energyPct, xpGain = GetBatteryChronosBenefits(subType)
    local maxCap = GetChronosMaxCapacity()
    local needsEnergy = (energyPct > 0) and (chronos.energy < maxCap - 0.01)
    local needsUpgrade = (xpGain > 0) and (chronos.level < GetChronosMaxLevel())
    return needsEnergy or needsUpgrade
end

-- 为柯罗诺斯结算一颗电池的充能与升级经验
local function ApplyBatteryToChronos(subType)
    local cfg = CONFIG.CHRONOS
    local energyPct, xpGain = GetBatteryChronosBenefits(subType)

    -- 先算升级，这样若未来开启了 CAPACITY_PER_LEVEL_SECONDS，普通电池会直接回满新上限
    local leveledUp = false
    local maxLv = GetChronosMaxLevel()
    if xpGain > 0 and chronos.level < maxLv then
        chronos.xp = chronos.xp + xpGain
        while chronos.level < maxLv and chronos.xp >= cfg.XP_PER_LEVEL do
            chronos.xp = chronos.xp - cfg.XP_PER_LEVEL
            chronos.level = chronos.level + 1
            leveledUp = true
        end
        if chronos.level >= maxLv then
            chronos.xp = 0
        end
    end

    local maxCap = GetChronosMaxCapacity()
    if energyPct >= 1.0 then
        chronos.energy = maxCap
    elseif energyPct > 0 then
        chronos.energy = math.min(maxCap, chronos.energy + maxCap * energyPct)
    end

    if leveledUp then
        local scale = GetChronosLevelTimeScale(chronos.level)
        local lvLabel = (chronos.level >= maxLv) and "MAX" or ("LV." .. tostring(chronos.level))
        chronos.levelUpToastText = string.format("CHRONOS %s (%.2fx)", lvLabel, scale)
        chronos.levelUpToastFrames = 120
        sfx:Play(SoundEffect.SOUND_THUMBSUP or SoundEffect.SOUND_POWERUP1, 0.85, 0, false, 1.15)
    end
end

-- 检测按住激活键（Left Shift 或自定义键位）
local function IsChronosHoldKeyDown(player)
    local cfg = CONFIG.CHRONOS
    local idx = player.ControllerIndex
    if cfg.HOLD_KEY and Input.IsButtonPressed(cfg.HOLD_KEY, idx) then
        return true
    end
    if cfg.ALT_HOLD_KEY and Input.IsButtonPressed(cfg.ALT_HOLD_KEY, idx) then
        return true
    end
    return false
end

-- ============================================================================
-- 敌弹加速与时间缩放公共接口
-- ============================================================================

-- 按倍率 factor 缩放子弹水平速度，并按物理公式同步垂直速度与净重力以严格维持原版落地射程
-- 运动学推导：水平速 × factor、滞空时间 ÷ factor => FallingSpeed × factor，净重力(FallingAccel + 0.1) × factor²
local function ApplyProjectileSpeedScale(proj, factor, preserveRange)
    if math.abs(factor - 1.0) < 0.001 then
        return
    end
    proj.Velocity = proj.Velocity * factor
    if preserveRange then
        proj.FallingSpeed = proj.FallingSpeed * factor
        local netGravity = proj.FallingAccel + 0.1
        if netGravity > 0 then
            proj.FallingAccel = (netGravity * factor * factor) - 0.1
        end
    end
end

-- 同步单颗敌弹的柯罗诺斯全局时间倍率（平飞弹与抛射弹均无缝同步缩放速度与重力）
local function SyncEnemyProjectileTimeScale(proj, pData)
    local desiredScale = GetCurrentGlobalTimeScale()
    local currentScale = pData.kzAppliedTimeScale or 1.0
    if math.abs(desiredScale - currentScale) > 0.001 then
        local ratio = desiredScale / currentScale
        ApplyProjectileSpeedScale(proj, ratio, true)
        pData.kzAppliedTimeScale = desiredScale
    end
end

-- ============================================================================
-- 柯罗诺斯分层压暗系统（地板/墙壁/杂物 -80%，障碍物/沟壑 -50%，敌人/零号/UI 100% 不变）
-- ============================================================================
local chronosDimmedGrids = {} -- [gridIdx] = saved Color copy
local chronosWallDimmerEffect = nil

local OBSTACLE_GRID_TYPES = {
    [GridEntityType.GRID_ROCK] = true,
    [GridEntityType.GRID_ROCKB] = true,
    [GridEntityType.GRID_ROCKT] = true,
    [GridEntityType.GRID_ROCK_BOMB] = true,
    [GridEntityType.GRID_ROCK_ALT] = true,
    [GridEntityType.GRID_PIT] = true,
    [GridEntityType.GRID_SPIKES] = true,
    [GridEntityType.GRID_SPIKES_ONOFF] = true,
    [GridEntityType.GRID_LOCK] = true,
    [GridEntityType.GRID_TNT] = true,
    [GridEntityType.GRID_POOP] = true,
    [GridEntityType.GRID_STATUE] = true,
    [GridEntityType.GRID_ROCK_SS] = true,
    [GridEntityType.GRID_PILLAR] = true,
    [GridEntityType.GRID_ROCK_SPIKED] = true,
    [GridEntityType.GRID_ROCK_ALT2] = true,
    [GridEntityType.GRID_ROCK_GOLD] = true,
}

local function CopyColor(c)
    return Color(c.R, c.G, c.B, c.A, c.RO, c.GO, c.BO)
end

local function ScaleColorBrightness(c, mult)
    return Color(c.R * mult, c.G * mult, c.B * mult, c.A, c.RO * mult, c.GO * mult, c.BO * mult)
end

local function ShouldKeepEntityBrightInChronos(ent)
    local eData = ent:GetData()
    if eData.kzChronosWallDimmer then
        return true
    end
    local t = ent.Type
    if t == EntityType.ENTITY_PLAYER then
        return true
    end
    if t == EntityType.ENTITY_PROJECTILE or t == EntityType.ENTITY_LASER or t == EntityType.ENTITY_TEAR then
        return not CONFIG.CHRONOS.DIM_PROJECTILES
    end
    if t ~= EntityType.ENTITY_FIREPLACE and (ent:IsVulnerableEnemy() or ent:IsActiveEnemy(false)) then
        return true
    end
    return false
end

local function EnsureChronosBackdropDimmer()
    local cfg = CONFIG.CHRONOS
    local dimAlpha = math.max(0.0, math.min(1.0, 1.0 - cfg.DIM_FLOOR_WALL_BRIGHTNESS))
    if dimAlpha <= 0.001 then
        return
    end

    local anchorPos = game:GetRoom():GetCenterPos()
    local p0 = Isaac.GetPlayer(0)
    if p0 and p0:Exists() then
        anchorPos = p0.Position
    end

    -- 统一挂在 SORTING_DOOR(1) 层：先铺满全屏 80% 黑遮罩（完整覆盖地板、四面墙、门与装饰，无接缝），
    -- 再于同一层用 50% 亮度重绘所有石头/沟壑/大便/尖刺等障碍物，使其精确呈 50% 亮度且依然严格位于敌人/零号/UI 之下
    if (not chronosWallDimmerEffect) or (not chronosWallDimmerEffect:Exists()) then
        local wfx = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.EFFECT_NULL, 0, anchorPos, Vector.Zero, nil):ToEffect()
        if wfx then
            wfx:GetData().kzChronosWallDimmer = true
            wfx.SortingLayer = SortingLayer.SORTING_DOOR
            wfx.DepthOffset = -9999
            chronosWallDimmerEffect = wfx
        end
    else
        chronosWallDimmerEffect.Position = anchorPos
        chronosWallDimmerEffect.SortingLayer = SortingLayer.SORTING_DOOR
        chronosWallDimmerEffect.DepthOffset = -9999
    end
end

local function RemoveChronosBackdropDimmer()
    if chronosWallDimmerEffect and chronosWallDimmerEffect:Exists() then
        chronosWallDimmerEffect:Remove()
    end
    chronosWallDimmerEffect = nil
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_EFFECT, EffectVariant.EFFECT_NULL)) do
        if ent:GetData().kzChronosWallDimmer then
            ent:Remove()
        end
    end
end

local function ApplyChronosWorldDimming()
    local cfg = CONFIG.CHRONOS
    if not cfg.DIM_WORLD then
        return
    end

    local obs = cfg.DIM_OBSTACLE_BRIGHTNESS
    local oth = cfg.DIM_OTHER_BRIGHTNESS

    -- 1. 地板与四面墙壁压暗 80%（SORTING_DOOR=1 严格位于地板/四面墙之上、所有网格实体/敌人/零号/UI 之下）
    EnsureChronosBackdropDimmer()

    -- 2. 网格实体（渲染在 SORTING_DOOR 之上，不会被暗场遮罩叠乘）：
    --    石头/沟壑/大便/尖刺/TNT 等障碍物精确压暗 50%（0.50 亮度）；门/装饰/地窖口/蜘蛛网等精确压暗 80%（0.20 亮度）
    local room = game:GetRoom()
    local gridSize = room:GetGridSize()
    for i = 0, gridSize - 1 do
        local g = room:GetGridEntity(i)
        if g then
            local sp = g:GetSprite()
            if sp then
                if not chronosDimmedGrids[i] then
                    chronosDimmedGrids[i] = CopyColor(sp.Color)
                end
                local orig = chronosDimmedGrids[i]
                local mult = OBSTACLE_GRID_TYPES[g:GetType()] and obs or oth
                sp.Color = ScaleColorBrightness(orig, mult)
            end
        end
    end

    -- 3. 场上实体：敌人、零号（及默认子弹）保持 100% 不变，其余掉落物/火堆/特效/机器/炸弹等一律压暗 80%
    for _, ent in ipairs(Isaac.GetRoomEntities()) do
        if ent:Exists() and not ShouldKeepEntityBrightInChronos(ent) then
            local eData = ent:GetData()
            local sp = ent:GetSprite()
            if sp then
                if not eData.kzPreChronosColor then
                    eData.kzPreChronosColor = CopyColor(sp.Color)
                end
                sp.Color = ScaleColorBrightness(eData.kzPreChronosColor, oth)
            end
        end
    end
end

local function RestoreChronosWorldDimming()
    RemoveChronosBackdropDimmer()

    local room = game:GetRoom()
    for gridIdx, origColor in pairs(chronosDimmedGrids) do
        local g = room:GetGridEntity(gridIdx)
        if g then
            local sp = g:GetSprite()
            if sp then
                sp.Color = origColor
            end
        end
    end
    chronosDimmedGrids = {}

    for _, ent in ipairs(Isaac.GetRoomEntities()) do
        if ent:Exists() then
            local eData = ent:GetData()
            if eData.kzPreChronosColor then
                local sp = ent:GetSprite()
                if sp then
                    sp.Color = eData.kzPreChronosColor
                end
                eData.kzPreChronosColor = nil
            end
        end
    end
end

-- 开启/关闭柯罗诺斯状态（立刻同步房间坏怀表状态、分层压暗与场上全部敌弹/炸弹速度，零帧延迟）
local function SetChronosActive(enabled)
    if chronos.active == enabled then
        return
    end
    chronos.active = enabled

    local room = game:GetRoom()
    if enabled then
        if CONFIG.CHRONOS.START_COST_SECONDS > 0 then
            chronos.energy = math.max(0, chronos.energy - CONFIG.CHRONOS.START_COST_SECONDS)
        end
        room:SetBrokenWatchState(1) -- 同步减慢怪物动画、AI 频率与 BGM 节奏
        ApplyChronosWorldDimming()
        sfx:Play(SoundEffect.SOUND_POWERUP1, 0.55, 0, false, 0.6)
    else
        room:SetBrokenWatchState(0)
        RestoreChronosWorldDimming()
        sfx:Play(SoundEffect.SOUND_POWERUP1, 0.4, 0, false, 1.35)
    end

    -- 立即同步当前场上所有子弹与玩家分裂泪弹的速度与重力，避免等待下一逻辑帧出现 1 帧突兀感
    local desiredScale = GetCurrentGlobalTimeScale()
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_PROJECTILE)) do
        local proj = ent:ToProjectile()
        if proj and not proj:IsDead() then
            local pData = proj:GetData()
            if pData.kzDeflected and pData.kzDeflectVel then
                proj.Velocity = pData.kzDeflectVel * desiredScale
            elseif not proj:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
                SyncEnemyProjectileTimeScale(proj, pData)
            end
        end
    end

    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_TEAR)) do
        local tear = ent:ToTear()
        if tear and not tear:IsDead() then
            local tData = tear:GetData()
            local curScale = tData.kzAppliedTimeScale or 1.0
            if math.abs(desiredScale - curScale) > 0.001 then
                local ratio = desiredScale / curScale
                tear.Velocity = tear.Velocity * ratio
                tear.FallingSpeed = tear.FallingSpeed * ratio
                tear.FallingAcceleration = tear.FallingAcceleration * (ratio * ratio)
                tData.kzAppliedTimeScale = desiredScale
            end
        end
    end

    -- 立即同步场上所有活动炸弹（含即爆炸弹/追踪即爆炸弹/普通炸弹）的速度与闪烁动画倍率
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_BOMB)) do
        local bomb = ent:ToBomb()
        if bomb and not bomb:IsDead() then
            local bData = bomb:GetData()
            local curScale = bData.kzAppliedTimeScale or 1.0
            if math.abs(desiredScale - curScale) > 0.001 then
                bomb.Velocity = bomb.Velocity * (desiredScale / curScale)
                bData.kzAppliedTimeScale = desiredScale
            end
            bomb:GetSprite().PlaybackSpeed = desiredScale
        end
    end

    -- 切换柯罗诺斯状态时同步重置 NPC 位移基准点，避免重开子弹时间时发生旧坐标回弹
    for _, ent in ipairs(Isaac.GetRoomEntities()) do
        if ent:ToNPC() then
            local nData = ent:GetData()
            nData.kzLastPos = enabled and ent.Position or nil
        end
    end
end

-- ============================================================================
-- 瞄准、扇形几何、冷却与伤害计算
-- ============================================================================
local function GetAimDirectionToCursor(player, fallbackDir)
    local mouseWorldPos = Input.GetMousePosition(true)
    local origin = player.Position + Vector(0, CONFIG.INPUT.AIM_ORIGIN_Y_OFFSET)
    local delta = mouseWorldPos - origin
    if delta:LengthSquared() > 0.001 then
        return delta:Normalized()
    end
    return fallbackDir or Vector(1, 0)
end

-- 计算挥刀冷却帧数（与面板射速 1:1 严格一致：面板显示 T 刀/秒，冷却即 30/T = MaxFireDelay + 1 逻辑帧，无额外上下限）
local function ComputeSlashCooldown(player)
    return math.max(0.25, player.MaxFireDelay + 1.0)
end

-- 计算当前挥刀扇形开合角度（射程平方根压缩曲线，60° ~ 180°）
local function ComputeSlashArcDegrees(player)
    local cfg = CONFIG.SLASH
    if not cfg.RANGE_SCALES_ARC then
        return cfg.BASE_ARC_DEGREES
    end

    local rangeRatio = math.max(0.25, player.TearRange / cfg.BASE_TEAR_RANGE)
    local rawArc = cfg.BASE_ARC_DEGREES + cfg.RANGE_ARC_GAIN * (math.sqrt(rangeRatio) - 1.0)
    return math.max(cfg.MIN_ARC_DEGREES, math.min(cfg.MAX_ARC_DEGREES, rawArc))
end

-- 计算体型与泪弹尺寸综合缩放倍率（变大等比放大；开启 ALLOW_SHRINK_BELOW_BASE 时允许缩小，最终保底不低于 MIN_SIZE_MULT = 0.50）
local function ComputeSlashSizeMult(player, swing)
    local cfg = CONFIG.SLASH
    if not cfg.SIZE_SCALES_RADIUS then
        return 1.0
    end

    local rawBody = (player.SpriteScale.X + player.SpriteScale.Y) * 0.5
    local normTear
    if debugOverrides.tearScale ~= nil then
        normTear = math.max(0.05, debugOverrides.tearScale)
    else
        local rawTear = (swing and swing.tearScale) or nil
        if not rawTear then
            local tp = player:GetTearHitParams(WeaponType.WEAPON_TEARS, 1.0, 1, nil)
            rawTear = (tp and tp.TearScale) or 1.015
        end
        -- 原版初始面板（Damage=3.5）对应的标准 TearScale ≈ 1.015，归一化确保开局严格为 1.00x
        normTear = rawTear / 1.015
    end

    local bodyScale
    local tearScale
    if cfg.ALLOW_SHRINK_BELOW_BASE then
        bodyScale = math.max(0.05, rawBody)
        tearScale = math.max(0.05, normTear)
    else
        bodyScale = math.max(1.0, rawBody)
        tearScale = math.max(1.0, normTear)
    end

    local combined = bodyScale * tearScale
    return math.max(cfg.MIN_SIZE_MULT, math.min(cfg.MAX_SIZE_MULT, combined))
end

-- 将角度规范化到 (-180, 180] 并计算两个方向之间的圆周最小夹角
local function CircularAngleDiffDeg(a, b)
    local diff = math.abs((a - b) % 360.0)
    if diff > 180.0 then
        diff = 360.0 - diff
    end
    return diff
end

-- 计算多向弹/多重射击对应的同时多把刀方向与张角（仅作用于左键武士刀，不影响居合斩）：
-- 1) 优先按原版方向排布（完美视力/内眼/变异蜘蛛/笨蛋帽/连体婴/书虫/妈妈的眼睛/洛基的角/眼瘤）；
-- 2) 若按原版方向存在任意两把刀光重叠（圆周夹角 < 单刀张角），则改为沿鼠标朝向均匀对称铺开，确保不重合。
local function ComputeMultiSlashLayout(player, primaryDir, baseArc)
    local mCfg = CONFIG.MULTISHOT
    if not mCfg.ENABLED then
        return { primaryDir }, baseArc
    end

    local rawAngles = {}

    -- 1. 正向多重射击数量（完美视力 +1，内眼 +2，变异蜘蛛 +3，书虫套装 25% 概率 +1）
    local forwardCount = 1
        + player:GetCollectibleNum(CollectibleType.COLLECTIBLE_20_20)
        + player:GetCollectibleNum(CollectibleType.COLLECTIBLE_INNER_EYE) * 2
        + player:GetCollectibleNum(CollectibleType.COLLECTIBLE_MUTANT_SPIDER) * 3
    if player:HasPlayerForm(PlayerForm.PLAYERFORM_BOOK_WORM) and math.random() < mCfg.BOOKWORM_CHANCE then
        forwardCount = forwardCount + 1
    end

    -- 笨蛋帽(c358)：正向拆成左前 -45° 与右前 +45° 两股
    if player:HasCollectible(CollectibleType.COLLECTIBLE_THE_WIZ) then
        for _ = 1, forwardCount do
            table.insert(rawAngles, -45.0)
            table.insert(rawAngles, 45.0)
        end
    else
        for _ = 1, forwardCount do
            table.insert(rawAngles, 0.0)
        end
    end

    -- 连体婴套装(PLAYERFORM_BABY)：额外追加左前 -45° 与右前 +45°
    if player:HasPlayerForm(PlayerForm.PLAYERFORM_BABY) then
        table.insert(rawAngles, -45.0)
        table.insert(rawAngles, 45.0)
    end

    -- 洛基的角(c87)：原版幸运公式（0幸运 25%，15幸运 100%）四向十字（+90° / 180° / -90°）
    local triggeredLoki = false
    if player:HasCollectible(CollectibleType.COLLECTIBLE_LOKIS_HORNS) then
        local lokiChance = math.min(1.0, 0.25 + math.max(0.0, player.Luck) * 0.05)
        if math.random() < lokiChance then
            triggeredLoki = true
            table.insert(rawAngles, 90.0)
            table.insert(rawAngles, 180.0)
            table.insert(rawAngles, -90.0)
        end
    end

    -- 妈妈的眼睛(c55)：原版幸运公式（0幸运 50%，5幸运 100%）追加正后方 180°（未触发洛基四向时追加，避免同向重复）
    if (not triggeredLoki) and player:HasCollectible(CollectibleType.COLLECTIBLE_MOMS_EYE) then
        local momChance = math.min(1.0, 0.50 + math.max(0.0, player.Luck) * 0.10)
        if math.random() < momChance then
            table.insert(rawAngles, 180.0)
        end
    end

    -- 眼瘤(c558)：概率向随机方向追加 1~3 把刀
    if player:HasCollectible(CollectibleType.COLLECTIBLE_EYE_SORE) and math.random() < mCfg.EYE_SORE_CHANCE then
        local extraRandom = math.random(1, 3)
        for _ = 1, extraRandom do
            table.insert(rawAngles, (math.random() * 360.0) - 180.0)
        end
    end

    local n = #rawAngles
    if n <= 1 then
        return { primaryDir }, baseArc
    end

    local maxBlades = math.max(1, mCfg.MAX_BLADES)
    if n > maxBlades then
        while #rawAngles > maxBlades do
            table.remove(rawAngles)
        end
        n = maxBlades
    end

    -- 2. 检测按原版方向排布时，是否存在任意两把刀光重叠
    local hasOverlap = false
    for i = 1, n - 1 do
        for j = i + 1, n do
            if CircularAngleDiffDeg(rawAngles[i], rawAngles[j]) < (baseArc - 0.5) then
                hasOverlap = true
                break
            end
        end
        if hasOverlap then
            break
        end
    end

    -- 3. 无重叠：直接采用原版方向；有重叠：沿鼠标朝向 0° 均匀对称铺开且保证互不重合
    local finalAngles
    local finalArc = baseArc
    if not hasOverlap then
        finalAngles = rawAngles
    else
        finalAngles = {}
        local gap = math.max(0.0, mCfg.GAP_DEGREES)
        local desiredStep = baseArc + gap
        local step
        if n * desiredStep <= 360.0 then
            step = desiredStep
        else
            -- 总张角超过 360° 时，将 N 把刀均匀排满整个 360° 圆周并把单刀张角收窄到 360/N，实现无缝 360° 且严格零重合
            step = 360.0 / n
            finalArc = math.max(10.0, step - gap)
        end

        local mid = (n + 1) * 0.5
        for i = 1, n do
            table.insert(finalAngles, (i - mid) * step)
        end
    end

    local dirs = {}
    for _, offsetDeg in ipairs(finalAngles) do
        table.insert(dirs, primaryDir:Rotated(offsetDeg):Normalized())
    end
    return dirs, finalArc
end

-- 计算玩家实际挥刀伤害（伤害 × 伤害修正 + 固定加成）
local function ComputeSlashDamage(player)
    local cfg = CONFIG.COMBAT
    if cfg.DAMAGE_MODE == "FLAT" then
        return cfg.FLAT_DAMAGE
    end
    return player.Damage * cfg.DAMAGE_MULT + cfg.FLAT_DAMAGE
end

-- 判断目标点是否落在以 playerPos 为圆心的标准扇形（半径 + 张角，或贴身保底圈）内
local function IsPointInSector(playerPos, targetPos, dir, maxRadius, minDot, graceRadius)
    local toTarget = targetPos - playerPos
    local distSq = toTarget:LengthSquared()
    if distSq > maxRadius * maxRadius then
        return false
    end
    if distSq <= graceRadius * graceRadius then
        return true
    end
    return toTarget:Normalized():Dot(dir) >= minDot
end

local function IsPointInAnySlashSector(playerPos, targetPos, dirs, maxRadius, minDot, graceRadius)
    for _, dir in ipairs(dirs) do
        if IsPointInSector(playerPos, targetPos, dir, maxRadius, minDot, graceRadius) then
            return true, dir
        end
    end
    return false, nil
end

local function IsSlashableFireplaceVariant(variant)
    if variant == 0 or variant == 1 or variant == 10 then
        return true
    end
    if CONFIG.INTERACTION.ALLOW_BLUE_PURPLE_FIRE and (variant == 2 or variant == 3 or variant == 12 or variant == 13) then
        return true
    end
    return false
end

-- ============================================================================
-- 弹反核心逻辑：抛射弹识别、目标方向重算、伤害计算与执行弹反
-- ============================================================================
local function CheckAndMarkLobbedProjectile(proj)
    local pData = proj:GetData()
    if pData.kzIsLobbed then
        return true
    end
    -- 已通过平飞校验并由我们施加了射程同步重力或时间缩放的子弹，不再用改写后的重力反过来误判
    if pData.kzSpeedBoosted or (pData.kzAppliedTimeScale and math.abs(pData.kzAppliedTimeScale - 1.0) > 0.001) then
        return false
    end

    local parryCfg = CONFIG.PARRY
    local reason = nil
    if proj.FallingSpeed <= parryCfg.LOB_UPWARD_SPEED_THRESHOLD then
        reason = "UpwardSpeed"
    elseif proj.FallingSpeed >= parryCfg.LOB_DOWNWARD_SPEED_THRESHOLD then
        reason = "DownwardSpeed"
    elseif proj.FallingAccel >= parryCfg.LOB_GRAVITY_THRESHOLD then
        reason = "HighGravity"
    elseif proj.Height <= parryCfg.LOB_HEIGHT_THRESHOLD then
        reason = "HighAltitude"
    elseif proj:HasProjectileFlags(ProjectileFlags.EXPLODE) then
        reason = "EXPLODE"
    elseif proj:HasProjectileFlags(ProjectileFlags.BOUNCE_FLOOR) then
        reason = "BOUNCE_FLOOR"
    end

    if reason then
        pData.kzIsLobbed = true
        pData.kzLobReason = reason
        pData.kzLobSnapshot = string.format(
            "reason=%s H=%.1f FSpd=%.2f FAcc=%.2f",
            reason, proj.Height, proj.FallingSpeed, proj.FallingAccel
        )
        return true
    end
    return false
end

local function IsValidDeflectTarget(ent)
    if ent == nil or ent:IsDead() or not ent:Exists() then
        return false
    end
    if ent:IsVulnerableEnemy() then
        return true
    end
    if ent.Type == EntityType.ENTITY_FIREPLACE
        and ent.HitPoints > 1.0
        and IsSlashableFireplaceVariant(ent.Variant)
    then
        return true
    end
    return false
end

local function ComputeDeflectDirection(proj, fallbackDir)
    local shooter = proj.SpawnerEntity
    if not IsValidDeflectTarget(shooter) and proj.Parent ~= nil then
        shooter = proj.Parent
    end

    if IsValidDeflectTarget(shooter) then
        local delta = shooter.Position - proj.Position
        if delta:LengthSquared() > 1.0 then
            return delta:Normalized()
        end
    end
    return fallbackDir
end

local function ComputeDeflectDamage(player, proj)
    local parryCfg = CONFIG.PARRY
    local bulletHeartDmg = math.max(1.0, proj.Damage)

    if parryCfg.USE_REAL_HEART_DAMAGE then
        local isWombOrLater = game:GetLevel():GetAbsoluteStage() >= LevelStage.STAGE4_1
        local spawnerNpc = proj.SpawnerEntity and proj.SpawnerEntity:ToNPC()
        local isChampion = (spawnerNpc ~= nil) and spawnerNpc:IsChampion()
        if (isWombOrLater or isChampion) and bulletHeartDmg < 2.0 then
            bulletHeartDmg = 2.0
        end
    end

    local slashDmg = ComputeSlashDamage(player)
    return bulletHeartDmg * slashDmg * parryCfg.DAMAGE_REDUCTION
end

local function DeflectProjectile(player, data, proj, slashDir)
    local parryCfg = CONFIG.PARRY
    local deflectDir = ComputeDeflectDirection(proj, slashDir)
    local deflectDmg = ComputeDeflectDamage(player, proj)
    local deflectVel = deflectDir * parryCfg.DEFLECT_SPEED

    local pData = proj:GetData()
    pData.kzDeflected = true
    pData.kzAlreadyHit = false
    pData.kzDeflectVel = deflectVel
    pData.kzDeflectDamage = deflectDmg
    pData.kzDeflectOwner = player
    pData.kzDeflectSlashId = data.slashId
    pData.kzDeflectAge = 0.0

    proj.ProjectileFlags = ProjectileFlags.HIT_ENEMIES | ProjectileFlags.CANT_HIT_PLAYER
    proj.SpawnerEntity = player
    proj.Parent = player

    proj.Velocity = deflectVel * GetCurrentGlobalTimeScale()
    proj.Height = parryCfg.DEFLECT_FLIGHT_HEIGHT
    proj.FallingSpeed = 0
    proj.FallingAccel = -0.1
    proj.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS
    proj.Damage = deflectDmg
    proj.Color = Color(0.35, 1.0, 1.0, 1.0, 0.28, 0.60, 0.72)

    if parryCfg.SPAWN_PARRY_SPARK then
        local sparkPos = proj.Position + Vector(0, proj.Height)
        local spark = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0, sparkPos, Vector.Zero, player)
        spark.Color = Color(0.6, 1.0, 1.0, 1.0, 0.3, 0.6, 0.7)
    end
end

-- 对单颗尚未加速的平飞敌弹执行一次性加速
local function TryBoostFlatEnemyProjectile(proj, pData)
    local cfg = CONFIG.ENEMY_BULLET
    if not cfg.ENABLED or pData.kzSpeedBoosted then
        return
    end

    local origSpeed = proj.Velocity:Length()
    if origSpeed < cfg.MIN_LAUNCH_SPEED then
        return
    end

    local targetSpeed = origSpeed * cfg.SPEED_MULT
    if cfg.MIN_SPEED_FLOOR > 0 and targetSpeed < cfg.MIN_SPEED_FLOOR then
        targetSpeed = cfg.MIN_SPEED_FLOOR
    end
    if cfg.MAX_SPEED > 0 and targetSpeed > cfg.MAX_SPEED then
        targetSpeed = math.max(origSpeed, cfg.MAX_SPEED)
    end

    local boostFactor = targetSpeed / origSpeed
    local oldFallAcc = proj.FallingAccel

    ApplyProjectileSpeedScale(proj, boostFactor, cfg.PRESERVE_VANILLA_RANGE)

    pData.kzSpeedBoosted = true
    pData.kzBoostFactor = boostFactor
    pData.kzAppliedTimeScale = 1.0

    if cfg.DEBUG_LOG_SPEED then
        print(string.format(
            "[KZ BulletBoost] %.2f -> %.2f (x%.2f) | FAcc: %.3f -> %.3f",
            origSpeed, targetSpeed, boostFactor, oldFallAcc, proj.FallingAccel
        ))
    end
end

-- ============================================================================
-- 掉落物隔空拾取过滤（参考遗骸骨棒；电池兼容柯罗诺斯缺电/升级抓取）
-- ============================================================================
local function CanSlashGrabPickup(player, pickup)
    if pickup:IsDead() or pickup.Wait > 0 or pickup:IsShopItem() or pickup.Price ~= 0 then
        return false
    end

    local pData = pickup:GetData()
    if pData.kzGrabCooldownFrame and game:GetFrameCount() < pData.kzGrabCooldownFrame then
        return false
    end

    if (pickup.Position - player.Position):LengthSquared() <= 400 then
        return false
    end

    local variant = pickup.Variant
    local subType = pickup.SubType
    local checkUsable = CONFIG.INTERACTION.ONLY_GRAB_USABLE_PICKUPS

    if variant == PickupVariant.PICKUP_HEART then
        if not checkUsable then
            return true
        end
        if subType == 1 or subType == 2 or subType == 5 or subType == 9 then
            return player:CanPickRedHearts()
        elseif subType == 3 or subType == 8 then
            return player:CanPickSoulHearts()
        elseif subType == 6 then
            return player:CanPickBlackHearts()
        elseif subType == 7 then
            return player:CanPickGoldenHearts()
        elseif subType == 10 then
            return player:CanPickRedHearts() or player:CanPickSoulHearts()
        elseif subType == 11 then
            return player:CanPickBoneHearts()
        elseif subType == 12 then
            return player:CanPickRottenHearts()
        end
        return true
    elseif variant == PickupVariant.PICKUP_COIN then
        return subType ~= 6
    elseif variant == PickupVariant.PICKUP_KEY then
        return true
    elseif variant == PickupVariant.PICKUP_BOMB then
        return subType == 1 or subType == 2 or subType == 4 or subType == 7
    elseif variant == PickupVariant.PICKUP_LIL_BATTERY then
        if not checkUsable then
            return true
        end
        return player:NeedsCharge() or CanChronosUseBattery(subType)
    elseif variant == PickupVariant.PICKUP_GRAB_BAG
        or variant == PickupVariant.PICKUP_PILL
        or variant == PickupVariant.PICKUP_TAROTCARD
    then
        return true
    end

    return false
end

-- 查询角色当前已装备的饰品数量与饰品槽上限（兼容妈妈的钱包/肚脐等双槽道具）
local function GetHeldTrinketCount(player)
    local maxSlots = math.max(1, player:GetMaxTrinkets())
    local count = 0
    for slot = 0, maxSlots - 1 do
        if player:GetTrinket(slot) ~= 0 then
            count = count + 1
        end
    end
    return count, maxSlots
end

-- 判断某个地上宝箱是否允许被武士刀隔空敲开（返回：可交互, 是否需免刺伤护盾）
local function GetSlashOpenableChestType(pickup)
    if pickup:IsDead() or pickup.Wait > 0 or pickup:IsShopItem() or pickup.Price ~= 0 then
        return false, false
    end
    if pickup.SubType == ChestSubType.CHEST_OPENED then
        return false, false
    end

    local v = pickup.Variant
    if v == PickupVariant.PICKUP_SPIKEDCHEST or v == PickupVariant.PICKUP_MIMICCHEST then
        return true, true
    end
    if v == PickupVariant.PICKUP_CHEST
        or v == PickupVariant.PICKUP_REDCHEST
        or v == PickupVariant.PICKUP_OLDCHEST
        or v == PickupVariant.PICKUP_WOODENCHEST
        or v == PickupVariant.PICKUP_MOMSCHEST
        or v == PickupVariant.PICKUP_HAUNTEDCHEST
    then
        return true, false
    end
    if CONFIG.INTERACTION.OPEN_LOCKED_CHESTS and (
        v == PickupVariant.PICKUP_LOCKEDCHEST
        or v == PickupVariant.PICKUP_ETERNALCHEST
        or v == PickupVariant.PICKUP_MEGACHEST
    ) then
        return true, false
    end
    return false, false
end

-- ============================================================================
-- 第二类通用泪弹特效、异常状态与幸运爆发兼容引擎（左键平 A + 居合斩）
-- ============================================================================
local function HasTearFlag(flags, flag)
    return flags ~= nil and flag ~= nil and (flags & flag) == flag
end

-- 根据本次挥刀掷出的特效与暴击结果，决定刀光与居合光痕的同步变色反馈（无特效时返回 nil 保持默认青白刀光）
local function ResolveKatanaSwingTint(flags, variant, isCrit, tpColor)
    if not CONFIG.SYNERGY.TINT_SLASH_ON_PROC then
        return nil
    end

    if HasTearFlag(flags, TearFlags.TEAR_NEEDLE) then
        return { 1.0, 0.45, 1.0 }
    elseif HasTearFlag(flags, TearFlags.TEAR_HORN) then
        return { 0.58, 0.25, 0.88 }
    elseif HasTearFlag(flags, TearFlags.TEAR_LIGHT_FROM_HEAVEN) then
        return { 1.0, 0.96, 0.58 }
    elseif HasTearFlag(flags, TearFlags.TEAR_PUNCH) then
        return { 1.0, 0.80, 0.38 }
    elseif variant == TearVariant.TOOTH or variant == TearVariant.RAZOR or isCrit then
        return { 1.0, 0.34, 0.32 }
    elseif HasTearFlag(flags, TearFlags.TEAR_EXPLOSIVE) or HasTearFlag(flags, TearFlags.TEAR_BURN) then
        return { 1.0, 0.54, 0.16 }
    elseif HasTearFlag(flags, TearFlags.TEAR_JACOBS) then
        return { 0.42, 0.88, 1.0 }
    elseif HasTearFlag(flags, TearFlags.TEAR_RIFT) then
        return { 0.68, 0.28, 1.0 }
    elseif HasTearFlag(flags, TearFlags.TEAR_MIDAS) or HasTearFlag(flags, TearFlags.TEAR_GREED_COIN) then
        return { 1.0, 0.88, 0.26 }
    elseif HasTearFlag(flags, TearFlags.TEAR_POISON)
        or HasTearFlag(flags, TearFlags.TEAR_BOOGER)
        or HasTearFlag(flags, TearFlags.TEAR_SPORE)
        or HasTearFlag(flags, TearFlags.TEAR_MYSTERIOUS_LIQUID_CREEP)
    then
        return { 0.46, 1.0, 0.42 }
    elseif HasTearFlag(flags, TearFlags.TEAR_ICE) or HasTearFlag(flags, TearFlags.TEAR_FREEZE) then
        return { 0.68, 0.96, 1.0 }
    elseif HasTearFlag(flags, TearFlags.TEAR_CHARM) then
        return { 1.0, 0.52, 0.86 }
    elseif HasTearFlag(flags, TearFlags.TEAR_FEAR) or HasTearFlag(flags, TearFlags.TEAR_DARK_MATTER) then
        return { 0.62, 0.38, 0.92 }
    elseif HasTearFlag(flags, TearFlags.TEAR_CONFUSION) or HasTearFlag(flags, TearFlags.TEAR_PERMANENT_CONFUSION) then
        return { 0.96, 0.94, 0.58 }
    elseif HasTearFlag(flags, TearFlags.TEAR_BAIT) then
        return { 1.0, 0.32, 0.28 }
    elseif HasTearFlag(flags, TearFlags.TEAR_MAGNETIZE) then
        return { 0.56, 0.72, 1.0 }
    elseif HasTearFlag(flags, TearFlags.TEAR_GODS_FLESH) then
        return { 1.0, 0.78, 0.84 }
    elseif HasTearFlag(flags, TearFlags.TEAR_STICKY) then
        return { 1.0, 0.74, 0.32 }
    end

    -- 兼容 3美元(c191)/水果蛋糕(c418)/黏土饼干(c570) 等纯改泪弹色的随机道具
    if tpColor and (math.abs(tpColor.R - 1.0) > 0.12 or math.abs(tpColor.G - 1.0) > 0.12 or math.abs(tpColor.B - 1.0) > 0.12) then
        return {
            math.max(0.25, math.min(1.0, tpColor.R)),
            math.max(0.25, math.min(1.0, tpColor.G)),
            math.max(0.25, math.min(1.0, tpColor.B)),
        }
    end
    return nil
end

-- 触发一次对零号安全的爆炸（供火焰意志 c257 与爆炸物 c401 共用）
local function TriggerSafeKatanaExplosion(player, data, pos, dmg, radiusMult, suppressSelf)
    if suppressSelf and data then
        data.kzSuppressSelfExplosionDmg = true
    end
    game:BombExplosionEffects(
        pos, dmg, TearFlags.TEAR_NORMAL, Color.Default,
        player, radiusMult, true, not suppressSelf, DamageFlag.DAMAGE_EXPLOSION
    )
    if suppressSelf and data then
        data.kzSuppressSelfExplosionDmg = false
    end
end

-- 挥刀 / 居合瞬间调用一次：按原版幸运公式掷出整刀统一的 TearFlags、暴击倍率、刀光变色，并触发断魂椒/鸟眼椒火焰
local function RollKatanaSwingParams(player, data, aimDir)
    local swing = {
        flags = TearFlags.TEAR_NORMAL,
        variant = TearVariant.BLUE,
        dmgMult = 1.0,
        flatBonus = 0.0,
        tearScale = 1.015,
        isCrit = false,
        isGreedProc = false,
        tint = nil,
    }
    if not CONFIG.SYNERGY.ENABLED then
        local tp = player:GetTearHitParams(WeaponType.WEAPON_TEARS, 1.0, data.slashParity or 1, nil)
        if tp and tp.TearScale and tp.TearScale > 0 then
            swing.tearScale = tp.TearScale
        end
        return swing
    end

    local synCfg = CONFIG.SYNERGY
    local tp = player:GetTearHitParams(WeaponType.WEAPON_TEARS, 1.0, data.slashParity or 1, nil)
    local flags = player.TearFlags
    local variant = TearVariant.BLUE
    local tpColor = nil

    if tp then
        flags = flags | tp.TearFlags
        variant = tp.TearVariant or TearVariant.BLUE
        tpColor = tp.TearColor
        if tp.TearScale and tp.TearScale > 0 then
            swing.tearScale = tp.TearScale
        end
        local baseStat = math.max(0.1, player.Damage)
        if tp.TearDamage and tp.TearDamage > 0 then
            local ratio = tp.TearDamage / baseStat
            swing.dmgMult = math.max(0.5, math.min(6.0, ratio))
            if ratio >= 1.75 then
                swing.isCrit = true
            end
        end
    end

    -- 贪婪的眼睛(c450)：每 20 次挥刀消耗 1 硬币，附带 1.5x+10 伤害与迈达斯变金效果
    if player:HasCollectible(CollectibleType.COLLECTIBLE_EYE_OF_GREED) and player:GetNumCoins() > 0 then
        data.eyeOfGreedCount = (data.eyeOfGreedCount or 0) + 1
        if data.eyeOfGreedCount >= 20 then
            data.eyeOfGreedCount = 0
            player:AddCoins(-1)
            flags = flags | TearFlags.TEAR_MIDAS | TearFlags.TEAR_GREED_COIN
            swing.dmgMult = math.max(swing.dmgMult, 1.5)
            swing.flatBonus = swing.flatBonus + 10.0
            swing.isCrit = true
            swing.isGreedProc = true
        end
    end

    -- 断魂椒(c495) / 鸟眼椒(c616)：按原版幸运公式（0幸运 1/12，10+幸运 50%）在出刀瞬间向前喷射火焰
    local launchDir = aimDir or Vector(1, 0)
    local flameSpeed = synCfg.FLAME_LAUNCH_SPEED * GetCurrentGlobalTimeScale()
    local luckChance = 1.0 / math.max(2, 12 - math.floor(player.Luck))

    if player:HasCollectible(CollectibleType.COLLECTIBLE_GHOST_PEPPER) and math.random() < luckChance then
        local flame = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.BLUE_FLAME, 0,
            player.Position + launchDir * 14, launchDir * flameSpeed, player
        ):ToEffect()
        if flame then
            flame.Parent = player
            flame.SpawnerEntity = player
            flame.CollisionDamage = math.max(12.0, player.Damage * 4.0)
            flame.Timeout = 60
            flame.Scale = 0.85
        end
        sfx:Play(SoundEffect.SOUND_RED_CANDLE, 0.75, 0, false, 1.15)
    end

    if player:HasCollectible(CollectibleType.COLLECTIBLE_BIRDS_EYE) and math.random() < luckChance then
        local flame = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.RED_CANDLE_FLAME, 0,
            player.Position + launchDir * 14, launchDir * flameSpeed, player
        ):ToEffect()
        if flame then
            flame.Parent = player
            flame.SpawnerEntity = player
            flame.CollisionDamage = math.max(12.0, player.Damage * 4.0)
            flame.Timeout = 300
            flame.Scale = 0.85
        end
        sfx:Play(SoundEffect.SOUND_RED_CANDLE, 0.75, 0, false, 0.95)
    end

    swing.flags = flags
    swing.variant = variant
    swing.tint = ResolveKatanaSwingTint(flags, variant, swing.isCrit, tpColor)
    return swing
end

-- 同步单颗玩家泪弹（分裂血泪/骨片/眼球/针）与柯罗诺斯全局时间流速（速度×r、下落速度×r、重力×r²）
local function SyncPlayerTearTimeScale(tear)
    if not tear or tear:IsDead() then
        return
    end
    local tData = tear:GetData()
    local desiredScale = GetCurrentGlobalTimeScale()
    local curScale = tData.kzAppliedTimeScale or 1.0
    if math.abs(desiredScale - curScale) > 0.001 then
        local ratio = desiredScale / curScale
        tear.Velocity = tear.Velocity * ratio
        tear.FallingSpeed = tear.FallingSpeed * ratio
        tear.FallingAcceleration = tear.FallingAcceleration * (ratio * ratio)
        tData.kzAppliedTimeScale = desiredScale
    end
end

-- 生成一颗由武士刀分裂/溅射出的泪弹（默认贴图为泪血症血泪 TearVariant.BLOOD，继承状态/追踪/弹跳等标志，且 1:1 同步柯罗诺斯）
local function SpawnKatanaSplitTear(player, pos, vel, dmg, scale, variant, inheritFlags, keepSelfFlags, fallSpeed, fallAccel)
    local sCfg = CONFIG.SPLIT
    local finalVariant = sCfg.FORCE_BLOOD_VARIANT_ALL and TearVariant.BLOOD or (variant or sCfg.DEFAULT_TEAR_VARIANT)
    local tear = Isaac.Spawn(EntityType.ENTITY_TEAR, finalVariant, 0, pos, vel, player):ToTear()
    if not tear then
        return nil
    end

    tear.CollisionDamage = math.max(0.5, dmg)
    tear.Scale = scale or 0.75
    tear.Height = -22.0
    if fallSpeed ~= nil then
        tear.FallingSpeed = fallSpeed
    end
    if fallAccel ~= nil then
        tear.FallingAcceleration = fallAccel
    end

    if inheritFlags then
        tear:AddTearFlags(inheritFlags)
        -- 清除自身递归分裂标志，保留追踪/异常状态/穿墙/穿透/弹跳/扁石/噗！等效果，防止无限死循环分裂
        tear:ClearTearFlags(
            TearFlags.TEAR_SPLIT
            | TearFlags.TEAR_QUADSPLIT
            | TearFlags.TEAR_BONE
            | TearFlags.TEAR_BURSTSPLIT
            | TearFlags.TEAR_ABSORB
        )
    end
    if keepSelfFlags then
        tear:AddTearFlags(keepSelfFlags)
    end

    SyncPlayerTearTimeScale(tear)
    return tear
end

-- 触发全部命中型分裂/溅射道具（寄生虫、柯吉猫的身体、复杂性骨折、泪血症、食泪症、扁石、噗！）
local function TriggerKatanaSplitEffects(player, target, hitDir, swingFlags)
    local sCfg = CONFIG.SPLIT
    if not sCfg.ENABLED then
        return
    end

    local flags = (swingFlags or TearFlags.TEAR_NORMAL) | player.TearFlags
    local baseDmg = math.max(1.0, player.Damage)
    local pos = target.Position
    local offsetDist = math.min(24.0, (target.Size or 12.0) * 0.65 + 6.0)

    -- 1. 寄生虫(c104)：垂直于挥刀方向左右各分裂出 1 颗血泪（共 2 颗，伤害减半）
    if HasTearFlag(flags, TearFlags.TEAR_SPLIT) or player:HasCollectible(CollectibleType.COLLECTIBLE_PARASITE) then
        local leftDir = hitDir:Rotated(-90):Normalized()
        local rightDir = hitDir:Rotated(90):Normalized()
        local pDmg = baseDmg * sCfg.PARASITE_DMG_MULT
        SpawnKatanaSplitTear(player, pos + leftDir * offsetDist, leftDir * 10.0, pDmg, 0.72, nil, flags, nil, -4.0, 0.12)
        SpawnKatanaSplitTear(player, pos + rightDir * offsetDist, rightDir * 10.0, pDmg, 0.72, nil, flags, nil, -4.0, 0.12)
    end

    -- 2. 柯吉猫的身体(c224)：四斜向分裂出 4 颗小血泪（伤害减半）
    if HasTearFlag(flags, TearFlags.TEAR_QUADSPLIT) or player:HasCollectible(CollectibleType.COLLECTIBLE_CRICKETS_BODY) then
        local cDmg = baseDmg * sCfg.CRICKET_BODY_DMG_MULT
        local baseAng = hitDir:GetAngleDegrees() + 45.0
        for k = 0, 3 do
            local ang = baseAng + k * 90.0 + (math.random() * 14.0 - 7.0)
            local dir = Vector.FromAngle(ang)
            SpawnKatanaSplitTear(player, pos + dir * offsetDist, dir * 7.8, cDmg, 0.65, nil, flags, nil, -5.5, 0.28)
        end
    end

    -- 3. 复杂性骨折(c453)：碎裂出 1~3 个小骨片（FORCE_BLOOD_VARIANT_ALL=false 时保留骨片贴图）
    if HasTearFlag(flags, TearFlags.TEAR_BONE) or player:HasCollectible(CollectibleType.COLLECTIBLE_COMPOUND_FRACTURE) then
        local bDmg = baseDmg * sCfg.FRACTURE_DMG_MULT
        local count = math.random(1, 3)
        for _ = 1, count do
            local dir = RandomVector()
            local spd = 6.5 + math.random() * 4.5
            SpawnKatanaSplitTear(player, pos + dir * offsetDist, dir * spd, bDmg, 0.70, TearVariant.BONE, flags, nil, -7.0 - math.random() * 3.0, 0.45)
        end
    end

    -- 4. 泪血症(c531)：高抛物线向四周爆裂出 6~10 颗大小不一的血泪
    if HasTearFlag(flags, TearFlags.TEAR_BURSTSPLIT) or player:HasCollectible(CollectibleType.COLLECTIBLE_HAEMOLACRIA) then
        local hDmg = baseDmg * sCfg.HAEMO_DMG_MULT
        local count = math.random(6, 10)
        for _ = 1, count do
            local dir = RandomVector()
            local spd = 3.8 + math.random() * 5.8
            local sc = 0.55 + math.random() * 0.50
            local fSpd = -(11.0 + math.random() * 8.0)
            local fAcc = 0.85 + math.random() * 0.40
            SpawnKatanaSplitTear(player, pos + dir * (offsetDist * 0.5), dir * spd, hDmg, sc, TearVariant.BLOOD, flags, nil, fSpd, fAcc)
        end
    end

    -- 5. 食泪症(c532)：射出 2 颗保留 TEAR_ABSORB 的血泪，减速融合后按原版引擎自动爆裂为 5~8 颗小泪弹
    if HasTearFlag(flags, TearFlags.TEAR_ABSORB) or player:HasCollectible(CollectibleType.COLLECTIBLE_LACHRYPHAGY) then
        local lDmg = baseDmg * sCfg.LACHRY_DMG_MULT
        local spread = { -16.0, 16.0 }
        for _, deg in ipairs(spread) do
            local dir = hitDir:Rotated(deg):Normalized()
            SpawnKatanaSplitTear(player, pos + dir * offsetDist, dir * 6.8, lDmg, 0.85, nil, flags, TearFlags.TEAR_ABSORB, -2.5, 0.05)
        end
    end

    -- 6. 扁石(c540)：落点水花溅射 0.25x 范围伤害 + 朝挥刀方向弹出一颗持续打水漂弹跳的血泪
    if HasTearFlag(flags, TearFlags.TEAR_HYDROBOUNCE) or player:HasCollectible(CollectibleType.COLLECTIBLE_FLAT_STONE) then
        local splashDmg = baseDmg * sCfg.FLAT_STONE_SPLASH_MULT
        Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.WATER_SPLASH, 0, pos, Vector.Zero, player)
        for _, other in ipairs(Isaac.FindInRadius(pos, 56, EntityPartition.ENEMY)) do
            if other:IsVulnerableEnemy() and not other:IsDead() and GetPtrHash(other) ~= GetPtrHash(target) then
                other:TakeDamage(splashDmg, 0, EntityRef(player), 0)
            end
        end
        SpawnKatanaSplitTear(player, pos + hitDir * offsetDist, hitDir * 9.5, baseDmg * 0.5, 0.80, nil, flags, TearFlags.TEAR_HYDROBOUNCE, -6.5, 0.45)
    end

    -- 7. 噗！(c529)：喷出 2 颗保留 TEAR_POP 的悬浮血眼泪弹，在场内互相弹开碰撞
    if HasTearFlag(flags, TearFlags.TEAR_POP) or player:HasCollectible(CollectibleType.COLLECTIBLE_POP) then
        local popDmg = baseDmg * sCfg.POP_DMG_MULT
        local angles = { -30.0, 30.0 }
        for _, deg in ipairs(angles) do
            local dir = hitDir:Rotated(deg):Normalized()
            SpawnKatanaSplitTear(player, pos + dir * offsetDist, dir * 7.2, popDmg, 0.85, TearVariant.EYE_BLOOD, flags, TearFlags.TEAR_POP, -1.0, 0.02)
        end
    end
end

-- 统一结算武士刀平 A 与居合斩对单个敌人的伤害、击退与全部第二/三类通用特效
local function ApplyKatanaEnemyHit(player, data, target, hitDir, baseDamage, knockbackSpeed, swing, isIaido)
    local combatCfg = CONFIG.COMBAT
    local synCfg = CONFIG.SYNERGY
    local timeScale = GetCurrentGlobalTimeScale()

    if (not synCfg.ENABLED) or (not swing) then
        target:TakeDamage(baseDamage, 0, EntityRef(player), 0)
        target.Velocity = target.Velocity + hitDir * (knockbackSpeed * timeScale)
        if not isIaido then
            sfx:Play(SoundEffect.SOUND_DEATH_BURST_SMALL, combatCfg.HIT_SFX_VOLUME, 0, false, combatCfg.HIT_SFX_PITCH)
        end
        return
    end

    local flags = swing.flags
    local finalDmg = baseDamage * swing.dmgMult + swing.flatBonus
    local damageFlags = 0
    local kbMult = 1.0
    local tData = target:GetData()

    -- 1. 伤害/击退修正类（背刺、强力安眠药、额外击退）
    if HasTearFlag(flags, TearFlags.TEAR_BACKSTAB) then
        local isFullHp = target.HitPoints >= (target.MaxHitPoints - 0.01)
        local isFromBehind = target.Velocity:LengthSquared() > 0.05 and target.Velocity:Normalized():Dot(hitDir) > 0.25
        if isFullHp or isFromBehind then
            finalDmg = finalDmg * 2.0
            target:AddEntityFlags(EntityFlag.FLAG_BLEED_OUT)
        end
    end

    if HasTearFlag(flags, TearFlags.TEAR_PUNCH) then
        kbMult = kbMult * 3.2
        finalDmg = finalDmg * 1.5
        target:AddConfusion(EntityRef(player), 90, false)
        sfx:Play(SoundEffect.SOUND_PUNCH, 0.85, 0, false, 1.0)
    elseif HasTearFlag(flags, TearFlags.TEAR_KNOCKBACK) then
        kbMult = kbMult * 1.55
    end

    -- 2. 击杀前必须预挂的标志（天王星致死冻结、贪婪致死掉钱、击杀掉落标记）
    if HasTearFlag(flags, TearFlags.TEAR_ICE) then
        target:AddEntityFlags(EntityFlag.FLAG_ICE)
    end
    if HasTearFlag(flags, TearFlags.TEAR_MIDAS) or HasTearFlag(flags, TearFlags.TEAR_COIN_DROP_DEATH) then
        damageFlags = damageFlags | DamageFlag.DAMAGE_SPAWN_COIN
    end
    if HasTearFlag(flags, TearFlags.TEAR_HP_DROP) then
        tData.kzDropHeart = true
    end
    if HasTearFlag(flags, TearFlags.TEAR_BLACK_HP_DROP)
        or (player:HasCollectible(CollectibleType.COLLECTIBLE_SERPENTS_KISS) and HasTearFlag(flags, TearFlags.TEAR_POISON))
    then
        tData.kzDropBlackHeart = true
    end
    if HasTearFlag(flags, TearFlags.TEAR_CARD_DROP_DEATH) then
        tData.kzDropCard = true
    end
    if HasTearFlag(flags, TearFlags.TEAR_RUNE_DROP_DEATH) then
        tData.kzDropRune = true
    end
    if HasTearFlag(flags, TearFlags.TEAR_ECOLI) then
        tData.kzTurnPoopOnKill = true
    end
    if CONFIG.SPLIT.ENABLED and player:HasCollectible(CollectibleType.COLLECTIBLE_VASCULITIS) then
        tData.kzVasculitisOwner = player
        tData.kzVasculitisFlags = flags
    end

    -- 3. 秒杀爆发类（安乐死 c496、小魔角 c503）
    local instaKilled = false
    if HasTearFlag(flags, TearFlags.TEAR_NEEDLE) then
        if not target:IsBoss() then
            instaKilled = true
            for k = 0, 9 do
                local ang = math.rad(k * 36)
                local vel = Vector(math.cos(ang), math.sin(ang)) * 9.5
                local tear = Isaac.Spawn(EntityType.ENTITY_TEAR, TearVariant.NEEDLE, 0, target.Position, vel, player):ToTear()
                if tear then
                    tear.CollisionDamage = baseDamage
                end
            end
            target:Kill()
            sfx:Play(SoundEffect.SOUND_DEATH_BURST_SMALL, 0.9, 0, false, 1.45)
        else
            finalDmg = finalDmg * 3.0
        end
    end

    if (not instaKilled) and HasTearFlag(flags, TearFlags.TEAR_HORN) then
        Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.BIG_HORN_HAND, 0, target.Position, Vector.Zero, player)
        sfx:Play(SoundEffect.SOUND_BIGHORN_HAND_APPEAR, 0.85, 0, false, 1.0)
        if not target:IsBoss() then
            instaKilled = true
            target:Kill()
        else
            finalDmg = finalDmg + 36.0
        end
    end

    -- 4. 结算主伤害、击退与打击音效/火花
    if not instaKilled then
        target:TakeDamage(finalDmg, damageFlags, EntityRef(player), 0)
        target.Velocity = target.Velocity + hitDir * (knockbackSpeed * kbMult * timeScale)
        if not isIaido then
            local hitPitch = swing.isCrit and (combatCfg.HIT_SFX_PITCH + 0.22) or combatCfg.HIT_SFX_PITCH
            sfx:Play(SoundEffect.SOUND_DEATH_BURST_SMALL, combatCfg.HIT_SFX_VOLUME, 0, false, hitPitch)
        end
    end

    if swing.tint then
        local spark = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0,
            target.Position + Vector(0, -14), Vector.Zero, player
        )
        local c = swing.tint
        spark.Color = Color(c[1], c[2], c[3], 1.0, c[1] * 0.3, c[2] * 0.3, c[3] * 0.3)
        if swing.isCrit then
            spark.SpriteScale = Vector(1.35, 1.35)
        end
    elseif isIaido then
        local spark = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0,
            target.Position + Vector(0, -14), Vector.Zero, player
        )
        spark.Color = Color(0.6, 1.0, 1.0, 1.0, 0.3, 0.6, 0.7)
    end

    -- 5. 异常状态挂载（敌人未当场死亡时生效）
    if (not target:IsDead()) and (not instaKilled) then
        local srcRef = EntityRef(player)
        if HasTearFlag(flags, TearFlags.TEAR_POISON) then
            target:AddPoison(srcRef, 120, player.Damage)
        end
        if HasTearFlag(flags, TearFlags.TEAR_SLOW) or HasTearFlag(flags, TearFlags.TEAR_GISH) then
            target:AddSlowing(srcRef, 120, 0.5, Color(0.55, 0.55, 0.68, 1, 0, 0, 0))
        end
        if HasTearFlag(flags, TearFlags.TEAR_FREEZE) then
            target:AddFreeze(srcRef, 90)
        end
        if HasTearFlag(flags, TearFlags.TEAR_CHARM) then
            target:AddCharmed(srcRef, 150)
        end
        if HasTearFlag(flags, TearFlags.TEAR_PERMANENT_CONFUSION) then
            target:AddConfusion(srcRef, 9999, false)
        elseif HasTearFlag(flags, TearFlags.TEAR_CONFUSION) then
            target:AddConfusion(srcRef, 120, false)
        end
        if HasTearFlag(flags, TearFlags.TEAR_FEAR) or HasTearFlag(flags, TearFlags.TEAR_DARK_MATTER) then
            target:AddFear(srcRef, 120)
        end
        if HasTearFlag(flags, TearFlags.TEAR_BURN) then
            target:AddBurn(srcRef, 120, player.Damage)
        end
        if HasTearFlag(flags, TearFlags.TEAR_MIDAS) then
            target:AddMidasFreeze(srcRef, 120)
        end
        if HasTearFlag(flags, TearFlags.TEAR_GODS_FLESH) then
            target:AddShrink(srcRef, 150)
        end
        if HasTearFlag(flags, TearFlags.TEAR_MAGNETIZE) then
            target:AddEntityFlags(EntityFlag.FLAG_MAGNETIZED)
        end
        if HasTearFlag(flags, TearFlags.TEAR_BAIT) then
            target:AddEntityFlags(EntityFlag.FLAG_BAITED)
        end
        if HasTearFlag(flags, TearFlags.TEAR_TELEPORT) and (not target:IsBoss()) then
            local room = game:GetRoom()
            local dest = room:FindFreePickupSpawnPosition(room:GetRandomPosition(40), 0, true)
            Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.POOF01, 0, target.Position, Vector.Zero, player)
            target.Position = dest
            Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.POOF01, 0, dest, Vector.Zero, player)
        end

        -- 粘性持续/定时引爆类（在 OnNpcUpdate 中按柯罗诺斯 1:1 游戏时间同步倒计时）
        if HasTearFlag(flags, TearFlags.TEAR_BOOGER) then
            tData.kzBooger = {
                owner = player,
                timeLeft = synCfg.BOOGER_DURATION_SEC * 30.0,
                tickAcc = 0.0,
                dmg = math.max(1.0, player.Damage),
            }
        end
        if HasTearFlag(flags, TearFlags.TEAR_STICKY) then
            if not tData.kzExplosivo then
                tData.kzExplosivo = {
                    owner = player,
                    fuseLeft = synCfg.EXPLOSIVO_FUSE_SEC * 30.0,
                    dmg = math.max(40.0, player.Damage + 60.0),
                }
            end
        end
        if HasTearFlag(flags, TearFlags.TEAR_SPORE) then
            if not tData.kzSpore then
                tData.kzSpore = {
                    owner = player,
                    fuseLeft = synCfg.MUCOR_FUSE_SEC * 30.0,
                    dmg = math.max(4.0, player.Damage * 2.0),
                }
            end
        end
    end

    -- 6. 范围衍生与命中生成类（即使当场斩杀也照常触发）
    -- 圣光(c374)：头顶降下神圣光柱
    if HasTearFlag(flags, TearFlags.TEAR_LIGHT_FROM_HEAVEN) then
        local beam = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.CRACK_THE_SKY, 0,
            target.Position, Vector.Zero, player
        ):ToEffect()
        if beam then
            beam.Parent = player
            beam.SpawnerEntity = player
            beam.CollisionDamage = math.max(5.0, player.Damage * synCfg.HOLY_LIGHT_DAMAGE_MULT)
        end
        sfx:Play(SoundEffect.SOUND_HOLY, 0.7, 0, false, 1.05)
    end

    -- 雅各布天梯(c494)：从受击点向周围最多 4 个敌人连锁电弧
    if HasTearFlag(flags, TearFlags.TEAR_JACOBS) then
        local candidates = {}
        local targetHash = GetPtrHash(target)
        for _, other in ipairs(Isaac.FindInRadius(target.Position, synCfg.JACOBS_CHAIN_RANGE, EntityPartition.ENEMY)) do
            if GetPtrHash(other) ~= targetHash and other:IsVulnerableEnemy() and not other:IsDead() then
                table.insert(candidates, { ent = other, distSq = (other.Position - target.Position):LengthSquared() })
            end
        end
        table.sort(candidates, function(a, b) return a.distSq < b.distSq end)

        local maxChains = math.min(synCfg.JACOBS_MAX_CHAINS, #candidates)
        local arcDmg = math.max(1.0, baseDamage * synCfg.JACOBS_DAMAGE_MULT)
        if maxChains > 0 then
            for ci = 1, maxChains do
                local other = candidates[ci].ent
                local delta = other.Position - target.Position
                local dist = delta:Length()
                local angle = delta:GetAngleDegrees()
                local arc = EntityLaser.ShootAngle(LaserVariant.ELECTRIC, target.Position, angle, 5, Vector(0, -12), player)
                if arc then
                    arc.MaxDistance = dist + other.Size
                    arc.CollisionDamage = arcDmg
                    arc.DisableFollowParent = true
                    arc.OneHit = true
                end
            end
        else
            local arc = EntityLaser.ShootAngle(LaserVariant.ELECTRIC, target.Position, hitDir:GetAngleDegrees(), 4, Vector(0, -12), player)
            if arc then
                arc.MaxDistance = 46
                arc.CollisionDamage = arcDmg
                arc.DisableFollowParent = true
                arc.OneHit = true
            end
        end
        sfx:Play(SoundEffect.SOUND_REDLIGHTNING_ZAP_WEAK, 0.65, 0, false, 1.15)
    end

    -- 邪眼裂口(c606)：在命中点生成持续吸引敌弹与怪物的裂隙黑洞
    if HasTearFlag(flags, TearFlags.TEAR_RIFT) then
        local rift = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.RIFT, 0,
            target.Position, Vector.Zero, player
        ):ToEffect()
        if rift then
            rift.Parent = player
            rift.SpawnerEntity = player
            rift.Timeout = 90
            rift.CollisionDamage = math.max(2.0, player.Damage * 0.5)
        end
    end

    -- 火焰意志(c257)等概率爆炸：按配置免疫对零号的自伤
    if HasTearFlag(flags, TearFlags.TEAR_EXPLOSIVE) then
        TriggerSafeKatanaExplosion(
            player, data, target.Position,
            math.max(30.0, finalDmg * 2.0), 0.85,
            synCfg.FIRE_MIND_NO_SELF_DAMAGE
        )
    end

    -- 神秘液体(c317)：生成腐蚀绿水迹
    if HasTearFlag(flags, TearFlags.TEAR_MYSTERIOUS_LIQUID_CREEP) then
        local creep = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.PLAYER_CREEP_GREEN, 0,
            target.Position, Vector.Zero, player
        ):ToEffect()
        if creep then
            creep.Parent = player
            creep.SpawnerEntity = player
        end
    end

    -- 拟寄生物(c461)：生成减速白水迹 + 蓝苍蝇或蓝蜘蛛
    if HasTearFlag(flags, TearFlags.TEAR_EGG) then
        local creep = Isaac.Spawn(
            EntityType.ENTITY_EFFECT, EffectVariant.PLAYER_CREEP_WHITE, 0,
            target.Position, Vector.Zero, player
        ):ToEffect()
        if creep then
            creep.Parent = player
            creep.SpawnerEntity = player
        end
        if math.random() < 0.5 then
            player:AddBlueFlies(1, target.Position, target)
        else
            player:AddBlueSpider(target.Position)
        end
    end

    -- 店主的头(c429) / 硬币掉落特效
    if HasTearFlag(flags, TearFlags.TEAR_COIN_DROP)
        or (HasTearFlag(flags, TearFlags.TEAR_GREED_COIN) and (not swing.isGreedProc) and math.random() < 0.08)
    then
        local cVel = RandomVector() * 2.8
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_COIN, CoinSubType.COIN_PENNY, target.Position, cVel, player)
    end

    -- 嗝屁猫套装：命中敌人生成 1 只蓝苍蝇
    if player:HasPlayerForm(PlayerForm.PLAYERFORM_GUPPY) then
        player:AddBlueFlies(1, target.Position, target)
    end

    -- 蝇人(c151)：命中敌人 1/6 概率生成 1 只蓝苍蝇
    if (HasTearFlag(flags, TearFlags.TEAR_MULLIGAN) or player:HasCollectible(CollectibleType.COLLECTIBLE_MULLIGAN))
        and math.random() < (1.0 / 6.0)
    then
        player:AddBlueFlies(1, target.Position, target)
    end

    -- 7. 第三类：分裂 / 溅射类（寄生虫/柯吉猫的身体/复杂性骨折/泪血症/食泪症/扁石/噗！）
    TriggerKatanaSplitEffects(player, target, hitDir, flags)
end

-- 触发毛霉菌病(c553)孢子炸裂（定时到期或宿主死亡时触发，使周围敌人中毒）
local function DetonateMucorSpore(ent, spore)
    local owner = (spore and spore.owner and spore.owner:Exists()) and spore.owner or Isaac.GetPlayer(0)
    local poof = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.POOF01, 0, ent.Position, Vector.Zero, owner)
    poof.Color = Color(0.55, 1.0, 0.35, 1.0, 0.1, 0.35, 0.05)
    sfx:Play(SoundEffect.SOUND_DEATH_BURST_SMALL, 0.65, 0, false, 0.85)
    for _, other in ipairs(Isaac.FindInRadius(ent.Position, 90, EntityPartition.ENEMY)) do
        if other:IsVulnerableEnemy() and not other:IsDead() then
            other:TakeDamage(spore.dmg, DamageFlag.DAMAGE_POISON_BURN, EntityRef(owner), 0)
            other:AddPoison(EntityRef(owner), 150, owner and owner.Damage or 3.5)
        end
    end
end

-- ============================================================================
-- 武士刀判定执行（弹反短窗口 + 砍怪 + 火堆/大便/TNT + 拍炸弹 + 开箱/饰品/掉落物）
-- ============================================================================
local function PerformSlashHitbox(player, data)
    local slashCfg = CONFIG.SLASH
    local combatCfg = CONFIG.COMBAT
    local parryCfg = CONFIG.PARRY
    local interCfg = CONFIG.INTERACTION

    local playerPos = player.Position
    local dirs = data.slashDirs
    local radius = data.slashRadius
    local minDot = math.cos(math.rad(data.slashArc * 0.5))
    local damage = ComputeSlashDamage(player)

    -- 1. 弹反敌方平飞子弹（仅在独立弹反短窗口内生效）
    if parryCfg.ENABLED and data.parryFramesLeft > 0 then
        local parryRadius = radius + parryCfg.RADIUS_BONUS
        local bullets = Isaac.FindInRadius(playerPos, parryRadius, EntityPartition.BULLET)
        local deflectedCount = 0

        for _, ent in ipairs(bullets) do
            local proj = ent:ToProjectile()
            if proj and not proj:IsDead() then
                local pData = proj:GetData()
                if (not pData.kzDeflected) and (not proj:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER)) then
                    local hit, hitDir = IsPointInAnySlashSector(
                        playerPos, proj.Position, dirs,
                        parryRadius + proj.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + proj.Size
                    )
                    if hit then
                        local isLobbed = parryCfg.BLOCK_LOBBED_PROJECTILES and CheckAndMarkLobbedProjectile(proj)
                        if not isLobbed then
                            DeflectProjectile(player, data, proj, hitDir)
                            deflectedCount = deflectedCount + 1
                        elseif parryCfg.DEBUG_LOG_BLOCKED_PARRY and not pData.kzLoggedBlock then
                            pData.kzLoggedBlock = true
                            print("[KZ Parry Blocked] " .. (pData.kzLobSnapshot or "lobbed"))
                        end
                    end
                end
            end
        end

        if deflectedCount > 0 then
            if parryCfg.RESET_COOLDOWN_ON_PARRY then
                data.slashCooldown = 0.0
            end
            sfx:Play(SoundEffect.SOUND_METAL_BLOCKBREAK, parryCfg.PARRY_SFX_VOLUME, 0, false, parryCfg.PARRY_SFX_PITCH)
            if parryCfg.SCREEN_SHAKE_FRAMES > 0 then
                game:ShakeScreen(parryCfg.SCREEN_SHAKE_FRAMES)
            end
        end
    end

    -- 2. 劈砍敌人（含第二类全部 TearFlags 状态、暴击与衍生特效）
    local enemies = Isaac.FindInRadius(playerPos, radius, EntityPartition.ENEMY)
    for _, ent in ipairs(enemies) do
        local hash = GetPtrHash(ent)
        if ent:IsVulnerableEnemy() and not ent:IsDead() and not data.hitEntities[hash] then
            local hit, hitDir = IsPointInAnySlashSector(
                playerPos, ent.Position, dirs,
                radius + ent.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + ent.Size
            )
            if hit then
                data.hitEntities[hash] = true
                ApplyKatanaEnemyHit(player, data, ent, hitDir, damage, combatCfg.KNOCKBACK_SPEED, data.slashSwing, false)
            end
        end
    end

    -- 3. 劈砍实体火堆
    if interCfg.HIT_FIREPLACE then
        for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE)) do
            local hash = GetPtrHash(ent)
            if not data.hitEntities[hash]
                and not ent:IsDead()
                and ent.HitPoints > 1.0
                and IsSlashableFireplaceVariant(ent.Variant)
            then
                local hit = IsPointInAnySlashSector(
                    playerPos, ent.Position, dirs,
                    radius + ent.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + ent.Size
                )
                if hit then
                    data.hitEntities[hash] = true
                    if interCfg.ONE_HIT_FIREPLACE then
                        -- 以撒引擎内部会把火堆单次非爆炸受击扣血锁成固定 1 格，需先压低至 2.0 再结算一次原版受击，确保一刀熄灭且保留原版音效/烟雾/掉落
                        ent.HitPoints = math.min(ent.HitPoints, 2.0)
                        for _ = 1, 5 do
                            if ent:IsDead() or ent.HitPoints <= 1.0 then
                                break
                            end
                            ent:TakeDamage(interCfg.FIREPLACE_DAMAGE, 0, EntityRef(player), 0)
                        end
                    else
                        ent:TakeDamage(interCfg.FIREPLACE_DAMAGE, 0, EntityRef(player), 0)
                    end
                end
            end
        end
    end

    -- 4. 劈砍可推动 TNT 桶
    if interCfg.HIT_TNT then
        for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_MOVABLE_TNT)) do
            local hash = GetPtrHash(ent)
            if not data.hitEntities[hash]
                and not ent:IsDead()
                and ent.HitPoints > 0.5
                and ent.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE
            then
                local hit = IsPointInAnySlashSector(
                    playerPos, ent.Position, dirs,
                    radius + ent.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + ent.Size
                )
                if hit then
                    data.hitEntities[hash] = true
                    ent:TakeDamage(interCfg.MOVABLE_TNT_DAMAGE, 0, EntityRef(player), 0)
                end
            end
        end
    end

    -- 4b. 挥刀拍飞所有未引爆的活体炸弹（普通/追踪/金即爆炸弹、玩家放置的炸弹、巨型炸弹等，仿照原版骨棒）
    if interCfg.HIT_BOMB then
        local timeScale = GetCurrentGlobalTimeScale()
        for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_BOMBDROP)) do
            local hash = GetPtrHash(ent)
            local bomb = ent:ToBomb()
            if bomb
                and not data.hitEntities[hash]
                and not bomb:IsDead()
                and bomb.Variant ~= BombVariant.BOMB_DECOY
                and bomb.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE
            then
                local bData = bomb:GetData()
                if not bData.kzDetonating then
                    local hit, hitDir = IsPointInAnySlashSector(
                        playerPos, bomb.Position, dirs,
                        radius + bomb.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + bomb.Size
                    )
                    if hit then
                        data.hitEntities[hash] = true
                        bomb.Velocity = hitDir * (interCfg.BOMB_KNOCKBACK_SPEED * timeScale)
                        bData.kzAppliedTimeScale = timeScale
                        bData.kzKnockbackFrames = interCfg.BOMB_KNOCKBACK_FREE_FRAMES

                        local spark = Isaac.Spawn(
                            EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0,
                            bomb.Position + Vector(0, -10), Vector.Zero, player
                        )
                        spark.Color = Color(0.75, 0.96, 1.0, 1.0, 0.2, 0.35, 0.45)
                        sfx:Play(SoundEffect.SOUND_METAL_BLOCKBREAK, 0.48, 0, false, 1.35)
                    end
                end
            end
        end
    end

    -- 5. 劈砍网格障碍物：大便、固定 TNT、旧版网格火堆
    if interCfg.HIT_POOP or interCfg.HIT_TNT or interCfg.HIT_FIREPLACE then
        local room = game:GetRoom()
        local pad = interCfg.GRID_HITBOX_PADDING
        local maxGridDist = radius + pad
        local scanExtent = math.ceil(maxGridDist / 20) * 20

        for dx = -scanExtent, scanExtent, 20 do
            for dy = -scanExtent, scanExtent, 20 do
                local gridIdx = room:GetGridIndex(playerPos + Vector(dx, dy))
                if gridIdx >= 0 and not data.hitGrids[gridIdx] then
                    local gridEnt = room:GetGridEntity(gridIdx)
                    if gridEnt then
                        local gridPos = room:GetGridPosition(gridIdx)
                        local hit = IsPointInAnySlashSector(
                            playerPos, gridPos, dirs,
                            maxGridDist, minDot, slashCfg.CLOSE_GRACE_RADIUS + pad
                        )
                        if hit then
                            local gType = gridEnt:GetType()
                            if gType == GridEntityType.GRID_POOP and interCfg.HIT_POOP and gridEnt.State < 1000 then
                                data.hitGrids[gridIdx] = true
                                gridEnt:Hurt(interCfg.POOP_HURT_DAMAGE)
                            elseif gType == GridEntityType.GRID_TNT and interCfg.HIT_TNT and gridEnt.State < 4 then
                                data.hitGrids[gridIdx] = true
                                gridEnt:Hurt(interCfg.TNT_HURT_DAMAGE)
                            elseif gType == GridEntityType.GRID_FIREPLACE and interCfg.HIT_FIREPLACE and gridEnt.State < 4 then
                                data.hitGrids[gridIdx] = true
                                gridEnt:Hurt(interCfg.POOP_HURT_DAMAGE)
                            end
                        end
                    end
                end
            end
        end
    end

    -- 6. 宝箱隔空开启（含刺箱/拟态箱无伤开）+ 地上饰品智能交互 + 基础掉落物隔空拾取
    if interCfg.GRAB_PICKUPS or interCfg.HIT_CHEST then
        local pickupRadius = radius + interCfg.PICKUP_RADIUS_BONUS
        local pickups = Isaac.FindInRadius(playerPos, pickupRadius, EntityPartition.PICKUP)
        local timeScale = GetCurrentGlobalTimeScale()
        for _, ent in ipairs(pickups) do
            local hash = GetPtrHash(ent)
            local pickup = ent:ToPickup()
            if pickup and not data.hitEntities[hash] then
                -- 6a. 隔空敲开宝箱（仿照原版骨棒：刺箱/拟态箱无伤打开，石头箱不可开）
                local canOpenChest, isSpikedChest = false, false
                if interCfg.HIT_CHEST then
                    canOpenChest, isSpikedChest = GetSlashOpenableChestType(pickup)
                end
                if canOpenChest then
                    local hit = IsPointInAnySlashSector(
                        playerPos, pickup.Position, dirs,
                        radius + pickup.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + pickup.Size
                    )
                    if hit then
                        data.hitEntities[hash] = true
                        local opened
                        if isSpikedChest then
                            data.kzSuppressChestSpikeDmg = true
                            opened = pickup:TryOpenChest()
                            data.kzSuppressChestSpikeDmg = false
                        else
                            opened = pickup:TryOpenChest(player)
                        end
                        if opened then
                            local spark = Isaac.Spawn(
                                EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0,
                                pickup.Position + Vector(0, -10), Vector.Zero, player
                            )
                            spark.Color = Color(0.85, 0.98, 1.0, 1.0, 0.2, 0.35, 0.45)
                        end
                    end
                -- 6b. 地上饰品交互：SMART（有空槽隔空拾取、槽满则挥刀拍飞不误换）/ PUSH_ONLY / GRAB_ALWAYS
                elseif interCfg.GRAB_PICKUPS
                    and pickup.Variant == PickupVariant.PICKUP_TRINKET
                    and (not pickup:IsDead())
                    and pickup.Wait == 0
                    and (not pickup:IsShopItem())
                    and pickup.Price == 0
                then
                    local hit, hitDir = IsPointInAnySlashSector(
                        playerPos, pickup.Position, dirs,
                        pickupRadius + pickup.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS + pickup.Size
                    )
                    if hit then
                        local pData = pickup:GetData()
                        local mode = interCfg.TRINKET_MODE or "GRAB_ALWAYS"
                        local heldCount, maxSlots = GetHeldTrinketCount(player)
                        local shouldGrab = (mode == "GRAB_ALWAYS")
                            or (mode == "SMART" and heldCount < maxSlots)

                        if shouldGrab then
                            local cdReady = (not pData.kzGrabCooldownFrame) or (game:GetFrameCount() >= pData.kzGrabCooldownFrame)
                            if cdReady and (not player:IsHoldingItem()) and (pickup.Position - playerPos):LengthSquared() > 400 then
                                data.hitEntities[hash] = true
                                pData.kzGrabCooldownFrame = game:GetFrameCount() + interCfg.PICKUP_REGRAB_COOLDOWN
                                pickup.Position = playerPos
                                pickup.Velocity = Vector.Zero
                            end
                        else
                            -- 饰品槽已满或 PUSH_ONLY：挥刀把地上饰品敲开，不误换当前饰品
                            data.hitEntities[hash] = true
                            local pushScale = math.max(0.4, timeScale)
                            pickup.Velocity = hitDir * (interCfg.TRINKET_KNOCKBACK_SPEED * pushScale)
                            local clinkSfx = SoundEffect.SOUND_BONE_BOUNCE or SoundEffect.SOUND_METAL_BLOCKBREAK
                            sfx:Play(clinkSfx, 0.42, 0, false, 1.45)
                            local spark = Isaac.Spawn(
                                EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0,
                                pickup.Position + Vector(0, -6), Vector.Zero, player
                            )
                            spark.Color = Color(0.85, 0.95, 1.0, 0.9, 0.15, 0.25, 0.35)
                        end
                    end
                -- 6c. 其余基础掉落物（硬币/钥匙/非即爆炸弹/红心/电池/袋子/药丸/卡牌）隔空直接拾取
                elseif interCfg.GRAB_PICKUPS then
                    local hit = IsPointInAnySlashSector(
                        playerPos, pickup.Position, dirs,
                        pickupRadius + pickup.Size, minDot, slashCfg.CLOSE_GRACE_RADIUS
                    )
                    if hit and CanSlashGrabPickup(player, pickup) then
                        data.hitEntities[hash] = true
                        pickup:GetData().kzGrabCooldownFrame = game:GetFrameCount() + interCfg.PICKUP_REGRAB_COOLDOWN
                        pickup.Position = playerPos
                        pickup.Velocity = Vector.Zero
                    end
                end
            end
        end
    end
end

-- ============================================================================
-- 触发一次挥刀
-- ============================================================================
local function StartSlash(player, data)
    local primaryDir = GetAimDirectionToCursor(player, data.slashDirs[1])
    local baseArc = ComputeSlashArcDegrees(player)
    local slashDirs, arc = ComputeMultiSlashLayout(player, primaryDir, baseArc)

    globalSlashSeq = globalSlashSeq + 1
    data.slashId = globalSlashSeq
    data.slashDirs = slashDirs
    data.slashArc = arc
    data.hitFramesLeft = CONFIG.SLASH.ACTIVE_HIT_FRAMES
    data.parryFramesLeft = CONFIG.PARRY.PARRY_ACTIVE_FRAMES
    data.slashCooldown = ComputeSlashCooldown(player)
    data.inputBufferLeft = 0
    data.hitEntities = {}
    data.hitGrids = {}

    if CONFIG.VISUAL.ALTERNATE_SWEEP then
        data.slashParity = -data.slashParity
    else
        data.slashParity = 1
    end

    -- 本次挥刀统一掷一次幸运与第二类 TearFlags 特效，并读取原版体型与泪弹尺寸同步放大刀刃判定与刀光
    local swing = RollKatanaSwingParams(player, data, primaryDir)
    data.slashSwing = swing
    local sizeMult = ComputeSlashSizeMult(player, swing)
    local radius = CONFIG.SLASH.HIT_RADIUS * sizeMult
    data.slashRadius = radius

    for _, dir in ipairs(data.slashDirs) do
        table.insert(data.visualSlashes, {
            dir = dir,
            arc = arc,
            radius = radius,
            sizeMult = sizeMult,
            parity = data.slashParity,
            tint = swing.tint,
            renderAge = 0.0,
            totalRenderFrames = math.max(2, CONFIG.VISUAL.SLASH_RENDER_FRAMES),
        })
    end

    local swingSfx = SoundEffect.SOUND_SWORD_SPIN or SoundEffect.SOUND_BIRD_FLAP
    local pitch = CONFIG.COMBAT.SWING_PITCH_BASE + (data.slashParity * CONFIG.COMBAT.SWING_PITCH_ALT)
    if sizeMult > 1.25 then
        pitch = pitch * math.max(0.68, 1.0 / math.sqrt(sizeMult))
    end
    if chronos.active then
        pitch = pitch * math.max(0.55, 0.55 + GetCurrentGlobalTimeScale())
    end
    sfx:Play(swingSfx, CONFIG.COMBAT.SWING_SFX_VOLUME, 0, false, pitch)

    if sizeMult >= CONFIG.SLASH.HEAVY_SWING_SHAKE_THRESHOLD and CONFIG.SLASH.HEAVY_SWING_SHAKE_FRAMES > 0 then
        game:ShakeScreen(CONFIG.SLASH.HEAVY_SWING_SHAKE_FRAMES)
    end

    -- 立刻执行首帧判定（零延迟手感），并按当前时间流速推进首帧
    PerformSlashHitbox(player, data)
    local step = GetCurrentGlobalTimeScale()
    data.hitFramesLeft = math.max(0.0, data.hitFramesLeft - step)
    data.parryFramesLeft = math.max(0.0, data.parryFramesLeft - step)
end

-- ============================================================================
-- 居合斩（短按平A，按住左键自动开柯罗诺斯瞄准，松手 1 帧瞬移闪现斩，代价 2 秒锁刀）
-- ============================================================================

-- 计算点 p 到线段 [a, b] 的最短距离平方（供居合路径斩击与高速飞刀扫掠共用）
local function DistPointToSegmentSq(p, a, b)
    local ab = b - a
    local lenSq = ab:LengthSquared()
    if lenSq <= 0.0001 then
        return (p - a):LengthSquared()
    end
    local t = (p - a):Dot(ab) / lenSq
    if t < 0.0 then
        t = 0.0
    elseif t > 1.0 then
        t = 1.0
    end
    local closest = a + ab * t
    return (p - closest):LengthSquared()
end

-- 检查某个世界坐标是否适合零号安全落地（避免卡进外墙、岩石、沟壑、大便或未熄灭火堆/可推动TNT里）
local function IsSafeIaidoLandingPos(room, pos, canFly, hazardEntities)
    if not room:IsPositionInRoom(pos, 10) then
        return false
    end

    -- 无论是否飞行，都不允许直接落在未熄灭的火堆（普火/红火/蓝火/紫火/白火/矿洞火）或未炸的可推动 TNT 上
    if hazardEntities then
        for _, ent in ipairs(hazardEntities) do
            local clearance = ent.Size + 14.0
            if (pos - ent.Position):LengthSquared() < clearance * clearance then
                return false
            end
        end
    end

    if canFly then
        return room:GetGridCollisionAtPos(pos) < GridCollisionClass.COLLISION_WALL
    end
    if room:GetGridCollisionAtPos(pos) ~= GridCollisionClass.COLLISION_NONE then
        return false
    end
    -- 额外检测脚底 ±6 像素四角，防止贴边卡进石头角或掉进沟壑边缘
    local offsets = { Vector(6, 0), Vector(-6, 0), Vector(0, 6), Vector(0, -6) }
    for _, off in ipairs(offsets) do
        local p = pos + off
        if (not room:IsPositionInRoom(p, 4))
            or room:GetGridCollisionAtPos(p) ~= GridCollisionClass.COLLISION_NONE
        then
            return false
        end
    end
    return true
end

-- 实时计算居合斩的安全落点与取消状态（路径可跨石头/沟壑/火堆，若目标点不安全则沿路径回退至最近空地）
local function ComputeIaidoTarget(player)
    local cfg = CONFIG.IAIDO
    local room = game:GetRoom()
    local startPos = player.Position
    local mouseWorldPos = Input.GetMousePosition(true)

    local aimOrigin = startPos + Vector(0, CONFIG.INPUT.AIM_ORIGIN_Y_OFFSET)
    local aimDelta = mouseWorldPos - aimOrigin
    local rawDist = aimDelta:Length()

    if rawDist < cfg.CANCEL_RADIUS then
        return startPos, Vector(1, 0), true
    end

    local dir = aimDelta:Normalized()
    local desiredDist = math.min(rawDist, cfg.MAX_RANGE)
    local canFly = player.CanFly

    -- 收集当前房间内所有未熄灭火堆与未爆炸的可推动 TNT，防止被选作居合落点
    local hazardEntities = {}
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE)) do
        if (not ent:IsDead()) and ent.Variant ~= 11 and ent.HitPoints > 1.0 then
            table.insert(hazardEntities, ent)
        end
    end
    for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_MOVABLE_TNT)) do
        if (not ent:IsDead()) and ent.HitPoints > 0.5 and ent.EntityCollisionClass ~= EntityCollisionClass.ENTCOLL_NONE then
            table.insert(hazardEntities, ent)
        end
    end

    -- 从最远目标点沿路径往回找第一个安全落点（保证可跨中间石头/沟壑/火堆，且绝不落入障碍或火堆里）
    local step = 6.0
    local bestPos = nil
    local d = desiredDist
    while d >= 12.0 do
        local candidate = startPos + dir * d
        if IsSafeIaidoLandingPos(room, candidate, canFly, hazardEntities) then
            bestPos = candidate
            break
        end
        d = d - step
    end

    if not bestPos then
        return startPos, dir, true
    end
    return bestPos, dir, false
end

-- 计算居合斩对路径上某个敌人的确定性预期伤害（用于瞄准阶段“必斩杀标红”提示，不含随机概率暴击）
local function ComputeIaidoPreviewDamage(player, ent, startPos, targetPos, aimDir)
    local dmg = ComputeSlashDamage(player) * CONFIG.IAIDO.DAMAGE_MULT
    if CONFIG.SYNERGY.ENABLED and player:HasCollectible(CollectibleType.COLLECTIBLE_BACKSTABBER) then
        local isFullHp = ent.HitPoints >= (ent.MaxHitPoints - 0.01)
        local isFromBehind = ent.Velocity:LengthSquared() > 0.05 and ent.Velocity:Normalized():Dot(aimDir) > 0.25
        if isFullHp or isFromBehind then
            dmg = dmg * 2.0
        end
    end
    return dmg
end

-- 计算居合后摇冷却逻辑帧数（与原版硫磺火完全一致：1/3 射速，即 (MaxFireDelay + 1) × 3）
-- 若玩家已持有原版硫磺火（引擎自身已将 MaxFireDelay 乘以 3），则不再重复乘 3
local function ComputeIaidoLockoutFrames(player)
    local cfg = CONFIG.IAIDO
    local mult = cfg.BRIMSTONE_DELAY_MULT
    if CollectibleType.COLLECTIBLE_BRIMSTONE and player:HasCollectible(CollectibleType.COLLECTIBLE_BRIMSTONE) then
        mult = 1.0
    end
    local frames = (math.max(-0.75, player.MaxFireDelay) + 1.0) * mult
    return math.max(cfg.LOCKOUT_MIN_FRAMES, frames)
end

-- 懒加载虚空之喉红色蓄力圈 Sprite（兼容热重载与多人联机）
local function EnsureIaidoChargeBarSprite(data)
    if data.iaidoChargeBarSprite and data.iaidoChargeBarSprite:IsLoaded() then
        return data.iaidoChargeBarSprite
    end
    local spr = Sprite()
    local anm2Path = CONFIG.IAIDO.LOCKOUT_CHARGEBAR_ANM2 or "gfx/chargebar_maw.anm2"
    spr:Load(anm2Path, true)
    if not spr:IsLoaded() then
        spr:Load("gfx/chargebar.anm2", true)
        spr.Color = Color(1.0, 0.25, 0.25, 1.0, 0, 0, 0)
    end
    data.iaidoChargeBarSprite = spr
    return spr
end

-- 执行 1 帧瞬移居合闪现斩
local function ExecuteIaidoDash(player, data, targetPos, dir)
    local cfg = CONFIG.IAIDO
    local interCfg = CONFIG.INTERACTION
    local startPos = player.Position

    -- 松开左键释放居合瞬间，若未按住 Shift 则立刻关闭柯罗诺斯，形成“暗场慢瞄 -> 亮屏瞬斩”的极强视觉反差
    if chronos.active and not IsChronosHoldKeyDown(player) then
        SetChronosActive(false)
    end

    -- 1. 1 帧瞬移到安全落点 + 落地 0.1s（3 帧）防擦伤无敌
    player.Position = targetPos
    player.Velocity = Vector.Zero
    data.iaidoPostIframes = cfg.POST_DASH_IFRAMES

    -- 2. 启动与原版硫磺火一致的收刀锁定（按游戏时间 1:1 倒计时）
    local lockFrames = ComputeIaidoLockoutFrames(player)
    data.iaidoLockout = lockFrames
    data.iaidoLockoutTotal = lockFrames
    data.iaidoChargeDisappearing = false
    data.iaidoDisappearAccum = 0.0
    data.slashCooldown = 0.0
    data.inputBufferLeft = 0

    -- 3. 斩切起点到终点整条直线路径上的所有可受伤敌人（居合斩同步受体型与泪弹尺寸加宽）
    local iaidoSwing = RollKatanaSwingParams(player, data, dir)
    local iaidoSizeMult = ComputeSlashSizeMult(player, iaidoSwing)
    local pathHalfW = cfg.PATH_HALF_WIDTH * iaidoSizeMult
    local segCenter = (startPos + targetPos) * 0.5
    local segHalfLen = (targetPos - startPos):Length() * 0.5
    local searchR = segHalfLen + pathHalfW + 40
    local damage = ComputeSlashDamage(player) * cfg.DAMAGE_MULT

    local enemies = Isaac.FindInRadius(segCenter, searchR, EntityPartition.ENEMY)
    local hitAnyEnemy = false
    for _, ent in ipairs(enemies) do
        if ent:IsVulnerableEnemy() and not ent:IsDead() then
            local hitR = pathHalfW + ent.Size
            if DistPointToSegmentSq(ent.Position, startPos, targetPos) <= hitR * hitR then
                hitAnyEnemy = true
                ApplyKatanaEnemyHit(player, data, ent, dir, damage, cfg.KNOCKBACK_SPEED, iaidoSwing, true)
            end
        end
    end

    -- 4. 顺手一刀劈碎路径上的普通/红火堆与大便（跳过 TNT 桶防止落地自爆）
    if interCfg.HIT_FIREPLACE then
        for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE)) do
            if not ent:IsDead() and ent.HitPoints > 1.0 and IsSlashableFireplaceVariant(ent.Variant) then
                local hitR = pathHalfW + ent.Size
                if DistPointToSegmentSq(ent.Position, startPos, targetPos) <= hitR * hitR then
                    ent.HitPoints = math.min(ent.HitPoints, 2.0)
                    for _ = 1, 5 do
                        if ent:IsDead() or ent.HitPoints <= 1.0 then break end
                        ent:TakeDamage(interCfg.FIREPLACE_DAMAGE, 0, EntityRef(player), 0)
                    end
                end
            end
        end
    end

    if interCfg.HIT_POOP then
        local room = game:GetRoom()
        local dist = (targetPos - startPos):Length()
        local samples = math.max(1, math.ceil(dist / 20))
        local checkedGrids = {}
        for s = 0, samples do
            local p = startPos + dir * (dist * (s / samples))
            local gridIdx = room:GetGridIndex(p)
            if gridIdx >= 0 and not checkedGrids[gridIdx] then
                checkedGrids[gridIdx] = true
                local g = room:GetGridEntity(gridIdx)
                if g and g:GetType() == GridEntityType.GRID_POOP and g.State < 1000 then
                    g:Hurt(interCfg.POOP_HURT_DAMAGE)
                end
            end
        end
    end

    -- 5. 推入直线居合刀光特效（附带本次附魔/暴击变色与尺寸加宽） + 音效 + 轻微震屏
    table.insert(data.iaidoVisuals, {
        startPos = startPos,
        endPos = targetPos,
        dir = dir,
        tint = iaidoSwing.tint,
        sizeMult = iaidoSizeMult,
        renderAge = 0.0,
        totalRenderFrames = math.max(4, cfg.BEAM_RENDER_FRAMES),
    })

    local drawSfx = SoundEffect.SOUND_SWORD_SPIN or SoundEffect.SOUND_BIRD_FLAP
    sfx:Play(drawSfx, 0.95, 0, false, 1.05)
    if hitAnyEnemy then
        sfx:Play(SoundEffect.SOUND_DEATH_BURST_SMALL, 0.85, 0, false, 1.05)
    end
    if cfg.SCREEN_SHAKE_FRAMES > 0 then
        game:ShakeScreen(cfg.SCREEN_SHAKE_FRAMES)
    end
end

-- 居合落地 0.1s（3 帧）防擦伤无敌判定 + 挥刀开刺箱/拟态箱免刺伤 + 火焰意志/爆炸物防自伤护盾
function mod:OnPlayerTakeDamage(ent, amount, flags, source, countdown)
    local player = ent:ToPlayer()
    if not player or not IsZero(player) then
        return nil
    end
    local data = GetZeroData(player)
    if data.iaidoPostIframes > 0 or data.kzSuppressChestSpikeDmg or data.kzSuppressSelfExplosionDmg then
        return false
    end
    return nil
end
mod:AddCallback(ModCallbacks.MC_ENTITY_TAKE_DMG, mod.OnPlayerTakeDamage, EntityType.ENTITY_PLAYER)

-- ============================================================================
-- 逻辑帧更新（30Hz）：居合收刀锁定、挥刀冷却与判定、右键投掷（1:1 时间同步）
-- ============================================================================
function mod:OnPeffectUpdate(player)
    if not IsZero(player) then
        return
    end

    local data = GetZeroData(player)
    local timeStep = GetCurrentGlobalTimeScale()

    -- 0.0 若控制台 kz 命令或开局/热重载需要刷新射速/体型缓存，在安全逻辑帧内触发重算
    if debugOverrides.pendingCacheFlags and debugOverrides.pendingCacheFlags ~= 0 then
        local flags = debugOverrides.pendingCacheFlags
        debugOverrides.pendingCacheFlags = 0
        for pi = 0, game:GetNumPlayers() - 1 do
            local p = Isaac.GetPlayer(pi)
            if IsZero(p) then
                p:AddCacheFlags(flags)
                p:EvaluateItems()
            end
        end
    end

    -- 0. 居合落地防擦伤无敌帧递减（现实逻辑帧，固定 0.1s）
    if data.iaidoPostIframes > 0 then
        data.iaidoPostIframes = data.iaidoPostIframes - 1
    end

    -- 0.1 居合收刀锁定（严格按游戏时间 1:1 递减，开柯罗诺斯也会同步拉长恢复时间）
    if data.iaidoLockout > 0 then
        data.iaidoLockout = math.max(0.0, data.iaidoLockout - timeStep)
        if data.iaidoLockout <= 0.001 then
            data.iaidoLockout = 0.0
            -- 触发原版红色蓄力圈 Disappear 收尾动画
            local barSpr = EnsureIaidoChargeBarSprite(data)
            if barSpr and barSpr:IsLoaded() then
                barSpr:Play("Disappear", true)
                data.iaidoChargeDisappearing = true
                data.iaidoDisappearAccum = 0.0
            end
            -- 后摇结束：清脆拔刀就绪“叮”声
            local chime = SoundEffect.SOUND_KEYPICKUP_GAUNTLET or SoundEffect.SOUND_PENNYPICKUP
            sfx:Play(chime, 0.65, 0, false, 1.55)
        end
    end

    -- 0.2 执行松开左键触发的瞬移居合斩
    if data.iaidoPendingDash then
        local req = data.iaidoPendingDash
        data.iaidoPendingDash = nil
        if player:AreControlsEnabled() and data.iaidoLockout <= 0.001 then
            ExecuteIaidoDash(player, data, req.targetPos, req.dir)
        end
    end

    -- 1. 接收鼠标左键点击并写入预输入缓冲（2 秒收刀期间禁止平 A 挥刀）
    local isMouseHeld = (not game:IsPaused()) and Input.IsMouseBtnPressed(CONFIG.INPUT.MOUSE_BUTTON)
    if latchedClick then
        latchedClick = false
        if data.iaidoLockout <= 0.001 then
            data.inputBufferLeft = math.max(1, CONFIG.INPUT.INPUT_BUFFER_FRAMES)
        end
    elseif CONFIG.INPUT.ALLOW_HOLD_TO_ATTACK and isMouseHeld and data.iaidoLockout <= 0.001 then
        data.inputBufferLeft = 1
    end

    -- 2. 按当前全局时间倍率 1:1 递减冷却与判定帧
    if data.slashCooldown > 0 then
        data.slashCooldown = math.max(0.0, data.slashCooldown - timeStep)
    end
    if data.hitFramesLeft > 0 then
        PerformSlashHitbox(player, data)
        data.hitFramesLeft = math.max(0.0, data.hitFramesLeft - timeStep)
        if data.parryFramesLeft > 0 then
            data.parryFramesLeft = math.max(0.0, data.parryFramesLeft - timeStep)
        end
    end

    -- 3. 若冷却完毕且未处于收刀锁定，立即出刀
    if data.inputBufferLeft > 0 then
        if data.iaidoLockout > 0.001 then
            data.inputBufferLeft = 0
        elseif data.slashCooldown <= 0.001 and player:AreControlsEnabled() then
            StartSlash(player, data)
        else
            data.inputBufferLeft = data.inputBufferLeft - 1
        end
    end

    -- 4. 右键投掷物触发（单次点击、防误双击冷却受柯罗诺斯 1:1 减速）
    if CONFIG.THROWABLE.ENABLED then
        if throwableState.cooldown > 0 then
            throwableState.cooldown = math.max(0.0, throwableState.cooldown - timeStep)
        end
        if latchedRightClick then
            latchedRightClick = false
            if throwableState.cooldown <= 0.001 and player:AreControlsEnabled() then
                if throwableState.count > 0 then
                    local tCfg = CONFIG.THROWABLE
                    local dir = GetAimDirectionToCursor(player, data.slashDirs[1])
                    local startPos = player.Position + dir * 10
                    local dmg = ComputeSlashDamage(player) * tCfg.DAMAGE_MULT

                    throwableState.count = throwableState.count - 1
                    throwableState.cooldown = tCfg.COOLDOWN_FRAMES

                    local knife = {
                        owner = player,
                        pos = startPos,
                        prevPos = startPos,
                        dir = dir,
                        speed = tCfg.SPEED,
                        damage = dmg,
                        hitRadius = tCfg.HIT_RADIUS,
                        bombFlags = player:GetBombFlags(), -- 快照当前持有的炸弹特效标志，供后续联动钩子直接读取
                        hitEntities = {},
                        trail = { startPos },
                        age = 0.0,
                        alive = true,
                    }

                    for _, hookFn in ipairs(THROWABLE_BOMB_HOOKS.OnThrow) do
                        hookFn(knife, player)
                    end

                    table.insert(throwableState.activeList, knife)
                    local throwSfx = SoundEffect.SOUND_SWORD_SPIN or SoundEffect.SOUND_BIRD_FLAP
                    local pitch = tCfg.THROW_SFX_PITCH
                    if chronos.active then
                        pitch = pitch * math.max(0.55, 0.55 + timeStep)
                    end
                    sfx:Play(throwSfx, tCfg.THROW_SFX_VOLUME, 0, false, pitch)
                else
                    sfx:Play(SoundEffect.SOUND_BOSS2INTRO_ERRORBUZZ, 0.45, 0, false, 1.3)
                end
            end
        end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_PEFFECT_UPDATE, mod.OnPeffectUpdate)

-- 更新所有飞行中的右键投掷物（1:1 同步柯罗诺斯 + 线段扫掠防穿模 + 穿透敌人 + 切碎平飞敌弹 + 飞越障碍撞外墙）
local function UpdateActiveThrowables()
    local list = throwableState.activeList
    if #list == 0 then
        return
    end

    local tCfg = CONFIG.THROWABLE
    local room = game:GetRoom()
    local timeScale = GetCurrentGlobalTimeScale()
    local combatCfg = CONFIG.COMBAT

    for idx = #list, 1, -1 do
        local knife = list[idx]
        if not knife.alive then
            table.remove(list, idx)
        else
            knife.prevPos = knife.pos
            local stepDist = knife.speed * timeScale
            local nextPos = knife.pos + knife.dir * stepDist

            -- 检查外墙碰撞（飞越岩石/大便/沟壑，仅撞房间外墙停止）
            local hitWall = false
            local samples = math.max(1, math.ceil(stepDist / 12))
            local actualEndPos = nextPos
            for s = 1, samples do
                local probe = knife.prevPos + knife.dir * (stepDist * (s / samples))
                if (not room:IsPositionInRoom(probe, 0))
                    or room:GetGridCollisionAtPos(probe) >= GridCollisionClass.COLLISION_WALL
                then
                    hitWall = true
                    actualEndPos = probe
                    break
                end
            end
            knife.pos = actualEndPos

            -- 记录拖尾轨迹点
            table.insert(knife.trail, 1, knife.pos)
            local maxTrail = math.max(1, tCfg.TRAIL_COUNT + 1)
            while #knife.trail > maxTrail do
                table.remove(knife.trail)
            end

            local segCenter = (knife.prevPos + knife.pos) * 0.5
            local segHalfLen = (knife.pos - knife.prevPos):Length() * 0.5
            local searchR = segHalfLen + knife.hitRadius + 32

            -- 1. 穿透命中路径上所有可受伤敌人（单把飞刀对同一敌人仅伤 1 次）
            local enemies = Isaac.FindInRadius(segCenter, searchR, EntityPartition.ENEMY)
            for _, ent in ipairs(enemies) do
                local hash = GetPtrHash(ent)
                if ent:IsVulnerableEnemy() and not ent:IsDead() and not knife.hitEntities[hash] then
                    local hitR = knife.hitRadius + ent.Size
                    if DistPointToSegmentSq(ent.Position, knife.prevPos, knife.pos) <= hitR * hitR then
                        knife.hitEntities[hash] = true
                        local owner = knife.owner or Isaac.GetPlayer(0)
                        ent:TakeDamage(knife.damage, 0, EntityRef(owner), 0)
                        ent.Velocity = ent.Velocity + knife.dir * (tCfg.KNOCKBACK_SPEED * timeScale)
                        sfx:Play(SoundEffect.SOUND_DEATH_BURST_SMALL, combatCfg.HIT_SFX_VOLUME, 0, false, combatCfg.HIT_SFX_PITCH + 0.15)
                        for _, hookFn in ipairs(THROWABLE_BOMB_HOOKS.OnHitEnemy) do
                            hookFn(knife, ent, owner)
                        end
                    end
                end
            end

            -- 2. 顺手切碎路径上的普通平飞敌弹（跳过抛射弧线弹）
            if tCfg.SLICE_FLAT_BULLETS then
                local bullets = Isaac.FindInRadius(segCenter, searchR, EntityPartition.BULLET)
                local slicedAny = false
                for _, ent in ipairs(bullets) do
                    local proj = ent:ToProjectile()
                    if proj and not proj:IsDead() then
                        local pData = proj:GetData()
                        if (not pData.kzDeflected) and (not proj:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER)) then
                            local isLobbed = CONFIG.PARRY.BLOCK_LOBBED_PROJECTILES and CheckAndMarkLobbedProjectile(proj)
                            if not isLobbed then
                                local hitR = knife.hitRadius + proj.Size + 4
                                if DistPointToSegmentSq(proj.Position, knife.prevPos, knife.pos) <= hitR * hitR then
                                    slicedAny = true
                                    local sparkPos = proj.Position + Vector(0, proj.Height)
                                    local spark = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0, sparkPos, Vector.Zero, knife.owner)
                                    spark.Color = Color(0.55, 1.0, 1.0, 1.0, 0.25, 0.55, 0.7)
                                    proj:Die()
                                end
                            end
                        end
                    end
                end
                if slicedAny then
                    sfx:Play(SoundEffect.SOUND_METAL_BLOCKBREAK, 0.55, 0, false, 1.85)
                end
            end

            for _, hookFn in ipairs(THROWABLE_BOMB_HOOKS.OnFlyTick) do
                hookFn(knife, timeScale)
            end

            knife.age = knife.age + timeScale
            if hitWall or knife.age >= tCfg.MAX_LIFETIME or not knife.alive then
                if hitWall then
                    local owner = knife.owner or Isaac.GetPlayer(0)
                    local spark = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0, knife.pos + Vector(0, tCfg.RENDER_Y_OFFSET), Vector.Zero, owner)
                    spark.Color = Color(0.85, 0.95, 1.0, 1.0, 0.2, 0.3, 0.4)
                    sfx:Play(SoundEffect.SOUND_METAL_BLOCKBREAK, 0.45, 0, false, 1.45)
                    for _, hookFn in ipairs(THROWABLE_BOMB_HOOKS.OnHitWall) do
                        hookFn(knife, owner)
                    end
                end
                table.remove(list, idx)
            end
        end
    end
end

-- 判断当前房间是否属于原版“双充能大房间”（1x2 / 2x1 / 2x2 / 4种L型房）
local function IsLargeRoomShape(shape)
    return shape == RoomShape.ROOMSHAPE_1x2
        or shape == RoomShape.ROOMSHAPE_2x1
        or shape == RoomShape.ROOMSHAPE_2x2
        or shape == RoomShape.ROOMSHAPE_LTL
        or shape == RoomShape.ROOMSHAPE_LTR
        or shape == RoomShape.ROOMSHAPE_LBL
        or shape == RoomShape.ROOMSHAPE_LBR
end

-- 清理房间奖励投掷物（小房 +1，大房 +2，上限 99；返回 nil 不干扰原版清房掉落）
function mod:OnPreSpawnCleanAward(rng, spawnPos)
    if not HasZeroInRun() or not CONFIG.THROWABLE.ENABLED then
        return nil
    end

    local tCfg = CONFIG.THROWABLE
    local shape = game:GetRoom():GetRoomShape()
    local reward = IsLargeRoomShape(shape) and tCfg.LARGE_ROOM_REWARD or tCfg.SMALL_ROOM_REWARD
    if reward > 0 then
        local maxCap = tCfg.MAX_COUNT
        if maxCap and maxCap >= 0 then
            throwableState.count = math.min(maxCap, throwableState.count + reward)
        else
            throwableState.count = throwableState.count + reward
        end
        throwableState.gainFlashFrames = 36
    end
    return nil
end
mod:AddCallback(ModCallbacks.MC_PRE_SPAWN_CLEAN_AWARD, mod.OnPreSpawnCleanAward)

-- 柯罗诺斯按住触发、实时扣能 + 更新飞行中的投掷物（30Hz）
function mod:OnPostUpdate()
    if not HasZeroInRun() then
        if chronos.active then
            SetChronosActive(false)
        end
        return
    end

    UpdateActiveThrowables()

    if not CONFIG.CHRONOS.ENABLED then
        if chronos.active then
            SetChronosActive(false)
        end
        return
    end

    -- 检查场上任一零号玩家是否正按住 Shift 或正处于左键居合瞄准态
    local anyHolding = false
    for i = 0, game:GetNumPlayers() - 1 do
        local p = Isaac.GetPlayer(i)
        if IsZero(p) and p:AreControlsEnabled() then
            local pData = GetZeroData(p)
            if IsChronosHoldKeyDown(p) or pData.iaidoAiming then
                anyHolding = true
            end
        end
    end

    local shouldBeActive = anyHolding and (chronos.energy > 0.001)
    if shouldBeActive and not chronos.active then
        SetChronosActive(true)
    elseif (not shouldBeActive) and chronos.active then
        SetChronosActive(false)
    end

    -- 开启期间按现实时间严格 1:1 扣能（30Hz => 每逻辑帧扣 1/30 秒），并维持分层压暗同步新生成物体
    if chronos.active then
        chronos.energy = chronos.energy - (1.0 / 30.0)
        if chronos.energy <= 0 then
            chronos.energy = 0
            SetChronosActive(false)
        else
            local room = game:GetRoom()
            if room:GetBrokenWatchState() ~= 1 then
                room:SetBrokenWatchState(1)
            end
            ApplyChronosWorldDimming()
        end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_UPDATE, mod.OnPostUpdate)

-- 怪物更新：1) 同步推进鼻窦炎/爆炸物/毛霉菌病等粘性特效（1:1 柯罗诺斯减速）；2) 柯罗诺斯位移慢放
function mod:OnNpcUpdate(npc)
    local nData = npc:GetData()
    local hasZero = HasZeroInRun()

    -- 1. 粘性持续/定时引爆类特效推进（无论是否开启柯罗诺斯都严格按 1:1 游戏时间推进）
    if hasZero and CONFIG.SYNERGY.ENABLED and (not npc:IsDead()) then
        local step = GetCurrentGlobalTimeScale()

        -- 鼻窦炎(c459) 粘性鼻屎：每秒造成 1x 角色伤害，持续 10 秒
        if nData.kzBooger then
            local b = nData.kzBooger
            b.timeLeft = b.timeLeft - step
            b.tickAcc = b.tickAcc + step
            if b.tickAcc >= 30.0 then
                b.tickAcc = b.tickAcc - 30.0
                local owner = (b.owner and b.owner:Exists()) and b.owner or Isaac.GetPlayer(0)
                npc:TakeDamage(b.dmg, DamageFlag.DAMAGE_BOOGER, EntityRef(owner), 0)
                npc:SetColor(Color(0.65, 1.0, 0.55, 1.0, 0, 0.18, 0), 6, 1, false, false)
            end
            if b.timeLeft <= 0 then
                nData.kzBooger = nil
            end
        end

        -- 爆炸物(c401) 粘性定时爆炸（按配置免疫对零号的自伤）
        if nData.kzExplosivo then
            local ex = nData.kzExplosivo
            ex.fuseLeft = ex.fuseLeft - step
            if math.floor(ex.fuseLeft) % 8 == 0 then
                npc:SetColor(Color(1.0, 0.72, 0.35, 1.0, 0.2, 0.08, 0), 4, 1, false, false)
            end
            if ex.fuseLeft <= 0 then
                nData.kzExplosivo = nil
                local owner = (ex.owner and ex.owner:Exists()) and ex.owner or Isaac.GetPlayer(0)
                local oData = (owner and IsZero(owner)) and GetZeroData(owner) or nil
                TriggerSafeKatanaExplosion(
                    owner, oData, npc.Position, ex.dmg, 0.9,
                    CONFIG.SYNERGY.EXPLOSIVO_NO_SELF_DAMAGE
                )
            end
        end

        -- 毛霉菌病(c553) 粘性孢子定时炸裂中毒
        if nData.kzSpore then
            local sp = nData.kzSpore
            sp.fuseLeft = sp.fuseLeft - step
            if sp.fuseLeft <= 0 then
                nData.kzSpore = nil
                DetonateMucorSpore(npc, sp)
            end
        end
    end

    -- 2. 柯罗诺斯怪物位移慢放（采用“位移缩放”而非每帧叠乘 Velocity，彻底避免大便怪/冲锋怪惯性归零原地冲刺）
    if not chronos.active or not hasZero then
        nData.kzLastPos = nil
        return
    end
    if npc:IsDead() or not npc:IsActiveEnemy(false) then
        nData.kzLastPos = nil
        return
    end

    if not nData.kzLastPos then
        nData.kzLastPos = npc.Position
        return
    end

    local scale = GetCurrentGlobalTimeScale()
    local baseline = math.max(0.1, CONFIG.CHRONOS.NPC_SLOW_BASELINE)
    if scale < baseline then
        local ratio = math.max(0.12, scale / baseline)
        local delta = npc.Position - nData.kzLastPos
        -- 仅对正常移动/冲刺位移做等比慢放（单帧位移 >= 60 像素视为瞬移类技能，不误拉回）
        if delta:LengthSquared() > 0.0001 and delta:LengthSquared() < 3600 then
            npc.Position = nData.kzLastPos + delta * ratio
        end
    end

    nData.kzLastPos = npc.Position
end
mod:AddCallback(ModCallbacks.MC_NPC_UPDATE, mod.OnNpcUpdate)

-- 敌人死亡时结算第二/三类击杀特效（毛霉菌病爆孢、血管炎爆血泪、红心/黑心/卡牌/符文掉落、大肠杆菌变大便）
function mod:OnKatanaEntityKill(ent)
    if not HasZeroInRun() then
        return
    end
    local nData = ent:GetData()

    -- 血管炎(c657)：敌人死亡时向四周爆出 6~8 颗继承效果的血泪
    if CONFIG.SPLIT.ENABLED and nData.kzVasculitisOwner then
        local owner = nData.kzVasculitisOwner:Exists() and nData.kzVasculitisOwner or Isaac.GetPlayer(0)
        local vFlags = nData.kzVasculitisFlags
        nData.kzVasculitisOwner = nil
        nData.kzVasculitisFlags = nil
        if owner then
            local count = math.random(6, 8)
            local vDmg = math.max(1.0, owner.Damage * CONFIG.SPLIT.VASCULITIS_DMG_MULT)
            for k = 1, count do
                local ang = (k / count) * 360.0 + (math.random() * 20.0 - 10.0)
                local dir = Vector.FromAngle(ang)
                SpawnKatanaSplitTear(owner, ent.Position + dir * 8.0, dir * (7.5 + math.random() * 2.5), vDmg, 0.85, TearVariant.BLOOD, vFlags, nil, -4.5, 0.16)
            end
        end
    end

    if not CONFIG.SYNERGY.ENABLED then
        return
    end
    if nData.kzSpore then
        local sp = nData.kzSpore
        nData.kzSpore = nil
        DetonateMucorSpore(ent, sp)
    end
    if nData.kzDropHeart and math.random() < 0.33 then
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART, HeartSubType.HEART_HALF, ent.Position, RandomVector() * 2.2, ent)
    end
    if nData.kzDropBlackHeart and math.random() < 0.15 then
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_HEART, HeartSubType.HEART_BLACK, ent.Position, RandomVector() * 2.2, ent)
    end
    if nData.kzDropCard then
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_TAROTCARD, 0, ent.Position, RandomVector() * 2.2, ent)
    end
    if nData.kzDropRune then
        local runeId = game:GetItemPool():GetCard(ent.InitSeed, false, true, true)
        Isaac.Spawn(EntityType.ENTITY_PICKUP, PickupVariant.PICKUP_TAROTCARD, runeId, ent.Position, RandomVector() * 2.2, ent)
    end
    if nData.kzTurnPoopOnKill and not ent:IsBoss() then
        local room = game:GetRoom()
        local gIdx = room:GetGridIndex(ent.Position)
        if gIdx >= 0 and not room:GetGridEntity(gIdx) then
            room:SpawnGridEntity(gIdx, GridEntityType.GRID_POOP, 0, ent.InitSeed, 0)
        end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_ENTITY_KILL, mod.OnKatanaEntityKill)

-- 玩家分裂/溅射出的泪弹同步柯罗诺斯 1:1 减速（速度与抛物线重力同步缩放）
function mod:OnTearUpdate(tear)
    if not HasZeroInRun() or not CONFIG.CHRONOS.ENABLED then
        return
    end
    SyncPlayerTearTimeScale(tear)
end
mod:AddCallback(ModCallbacks.MC_POST_TEAR_UPDATE, mod.OnTearUpdate)

-- 活动炸弹（即爆炸弹/追踪即爆炸弹/金即爆炸弹/普通炸弹）同步减速：移速 + 引信倒计时 + 闪烁动画 1:1 变慢
function mod:OnBombUpdate(bomb)
    if not HasZeroInRun() or not CONFIG.CHRONOS.ENABLED then
        return
    end
    if bomb:IsDead() then
        return
    end

    local bData = bomb:GetData()
    if not bData.kzFuseInit then
        bData.kzFuseInit = true
        -- 追踪即爆炸弹(4)与巨型炸弹(19)基础引信约 60 帧，普通即爆炸弹(3)/金即爆炸弹(18)/常规炸弹约 45 帧
        if bomb.Variant == 4 or bomb.Variant == 19 then
            bData.kzFuseLeft = 60.0
        else
            bData.kzFuseLeft = 45.0
        end
        bData.kzAppliedTimeScale = 1.0
    end

    local desiredScale = GetCurrentGlobalTimeScale()
    local curScale = bData.kzAppliedTimeScale or 1.0

    -- 1. 速度倍率同步（滑行/踢飞炸弹无缝缩放与恢复）
    if math.abs(desiredScale - curScale) > 0.001 then
        bomb.Velocity = bomb.Velocity * (desiredScale / curScale)
        bData.kzAppliedTimeScale = desiredScale
    end

    -- 2. 闪烁动画播放倍率同步
    bomb:GetSprite().PlaybackSpeed = desiredScale

    -- 3. 引信倒计时与追踪即爆炸弹追击速度同步
    if bData.kzKnockbackFrames and bData.kzKnockbackFrames > 0 then
        bData.kzKnockbackFrames = math.max(0.0, bData.kzKnockbackFrames - desiredScale)
    end

    if chronos.active then
        -- 追踪即爆炸弹(4)每帧会重新向玩家加速，按当前时间倍率压制其最大追击速度（刚被挥刀拍飞的短暂帧数内不截断击退速度）
        if bomb.Variant == 4 and (bData.kzKnockbackFrames or 0) <= 0.001 then
            local maxChaseSpeed = 4.5 * desiredScale
            local curSpeed = bomb.Velocity:Length()
            if curSpeed > maxChaseSpeed then
                bomb.Velocity = bomb.Velocity:Normalized() * maxChaseSpeed
            end
        end

        if not bData.kzDetonating then
            bData.kzFuseLeft = bData.kzFuseLeft - desiredScale
            if bData.kzFuseLeft > 1.0 then
                bomb:SetExplosionCountdown(math.max(2, math.ceil(bData.kzFuseLeft)))
            else
                -- 倒计时归零：设为 0 并交还引擎立刻引爆，不再重复覆盖倒计时
                bData.kzDetonating = true
                bomb:SetExplosionCountdown(0)
            end
        end
    else
        bData.kzFuseLeft = math.max(1.0, bData.kzFuseLeft - 1.0)
    end
end
mod:AddCallback(ModCallbacks.MC_POST_BOMB_UPDATE, mod.OnBombUpdate)

-- ============================================================================
-- 商店电池定价（7 硬币）与电池充能/升级拾取逻辑
-- ============================================================================
local function GetTotalSteamSaleCount()
    local count = 0
    for i = 0, game:GetNumPlayers() - 1 do
        local p = Isaac.GetPlayer(i)
        if p then
            count = count + p:GetCollectibleNum(CollectibleType.COLLECTIBLE_STEAM_SALE)
        end
    end
    return count
end

-- 将零号对局中商店里的普通电池售价统一改为 7 硬币（兼容蒸汽特卖打折与商店信用卡免费）
function mod:OnBatteryPickupUpdate(pickup)
    if not HasZeroInRun() or not CONFIG.CHRONOS.ENABLED then
        return
    end
    if pickup.SubType ~= 1 then -- 仅改商店普通电池（5 -> 7），不干扰巨型电池等特殊定价
        return
    end
    if not pickup:IsShopItem() or pickup.Price <= 0 then
        return
    end

    local steamSales = GetTotalSteamSaleCount()
    local pData = pickup:GetData()
    if pData.kzShopPriceApplied and pData.kzShopSteamSales == steamSales then
        return
    end

    local basePrice = CONFIG.CHRONOS.SHOP_BATTERY_PRICE
    local finalPrice = (steamSales > 0) and math.floor(basePrice / (steamSales + 1)) or basePrice
    pickup.AutoUpdatePrice = false
    pickup.Price = math.max(1, finalPrice)
    pData.kzShopPriceApplied = true
    pData.kzShopSteamSales = steamSales
end
mod:AddCallback(ModCallbacks.MC_POST_PICKUP_UPDATE, mod.OnBatteryPickupUpdate, PickupVariant.PICKUP_LIL_BATTERY)

-- 拾取电池：充能 + 升级双生效，不抢主手主动道具充能，满电未满级也可买/吃电池升级
function mod:OnPreBatteryCollision(pickup, collider, low)
    if not CONFIG.CHRONOS.ENABLED then
        return nil
    end
    local player = collider:ToPlayer()
    if not player or not IsZero(player) then
        return nil
    end
    if pickup.Wait > 0 or pickup:IsDead() or player:IsHoldingItem() then
        return nil
    end

    local pData = pickup:GetData()
    if pData.kzConsumedByChronos then
        return true
    end

    local wantsPrimary = player:NeedsCharge()
    local wantsChronos = CanChronosUseBattery(pickup.SubType)
    if (not wantsPrimary) and (not wantsChronos) then
        return nil
    end

    local isShop = pickup:IsShopItem() or pickup.Price ~= 0
    if isShop then
        local isFree = (pickup.Price == PickupPrice.PRICE_FREE)
        local canAffordCoin = (pickup.Price > 0) and (player:GetNumCoins() >= pickup.Price)
        if not (isFree or canAffordCoin) then
            return nil
        end

        if wantsPrimary then
            -- 主手主动道具需要充能：交给原版扣钱+充能，同时顺手把柯罗诺斯充能/升级加上
            if wantsChronos then
                pData.kzConsumedByChronos = true
                ApplyBatteryToChronos(pickup.SubType)
            end
            return nil
        else
            -- 主手已满或无主手道具：由我们扣钱并吃掉商店电池，给柯罗诺斯充能/升级
            pData.kzConsumedByChronos = true
            if pickup.Price > 0 then
                player:AddCoins(-pickup.Price)
            elseif isFree and player:HasTrinket(TrinketType.TRINKET_STORE_CREDIT) then
                player:TryRemoveTrinket(TrinketType.TRINKET_STORE_CREDIT)
            end
            ApplyBatteryToChronos(pickup.SubType)
            sfx:Play(SoundEffect.SOUND_BATTERYCHARGE, 0.9, 0, false, 1.0)
            sfx:Play(SoundEffect.SOUND_CASH_REGISTER, 0.7, 0, false, 1.0)
            pickup:Remove()
            return true
        end
    else
        -- 地上免费电池
        if wantsPrimary then
            if wantsChronos then
                pData.kzConsumedByChronos = true
                ApplyBatteryToChronos(pickup.SubType)
            end
            return nil
        else
            pData.kzConsumedByChronos = true
            ApplyBatteryToChronos(pickup.SubType)
            sfx:Play(SoundEffect.SOUND_BATTERYCHARGE, 0.9, 0, false, 1.0)
            local spark = Isaac.Spawn(EntityType.ENTITY_EFFECT, EffectVariant.IMPACT, 0, pickup.Position, Vector.Zero, player)
            spark.Color = Color(0.4, 0.95, 1.0, 1.0, 0.2, 0.4, 0.6)
            pickup:Remove()
            return true
        end
    end
end
mod:AddCallback(ModCallbacks.MC_PRE_PICKUP_COLLISION, mod.OnPreBatteryCollision, PickupVariant.PICKUP_LIL_BATTERY)

-- ============================================================================
-- 敌弹实时监听与弹反后飞行维持（30Hz）
-- ============================================================================
function mod:OnProjectileUpdate(proj)
    if not HasZeroInRun() then
        return
    end

    local pData = proj:GetData()
    local timeScale = GetCurrentGlobalTimeScale()

    if pData.kzDeflected then
        -- 持续锁定高速直线（乘以当前柯罗诺斯时间倍率）、零重力平飞、飞越障碍
        proj.Velocity = pData.kzDeflectVel * timeScale
        proj.Height = CONFIG.PARRY.DEFLECT_FLIGHT_HEIGHT
        proj.FallingSpeed = 0
        proj.FallingAccel = -0.1
        proj.GridCollisionClass = EntityGridCollisionClass.GRIDCOLL_WALLS

        pData.kzDeflectAge = (pData.kzDeflectAge or 0.0) + timeScale
        if pData.kzDeflectAge > CONFIG.PARRY.DEFLECT_MAX_LIFETIME then
            proj:Die()
            return
        end

        if (not pData.kzAlreadyHit) and CONFIG.INTERACTION.HIT_FIREPLACE then
            for _, ent in ipairs(Isaac.FindByType(EntityType.ENTITY_FIREPLACE)) do
                if not ent:IsDead() and ent.HitPoints > 1.0 and IsSlashableFireplaceVariant(ent.Variant) then
                    local hitDist = ent.Size + proj.Size + 4
                    if (ent.Position - proj.Position):LengthSquared() <= hitDist * hitDist then
                        pData.kzAlreadyHit = true
                        local owner = pData.kzDeflectOwner or Isaac.GetPlayer(0)
                        ent:TakeDamage(pData.kzDeflectDamage, 0, EntityRef(owner), 0)
                        proj:Die()
                        return
                    end
                end
            end
        end
        return
    end

    if proj:HasProjectileFlags(ProjectileFlags.CANT_HIT_PLAYER) then
        return
    end

    -- 1. 先在原始未加速状态下判定是否为抛射/高抛弧线弹
    local isLobbed = CheckAndMarkLobbedProjectile(proj)

    -- 2. 跳过抛射弹，仅对平飞敌弹执行一次性加速 + 射程重力同步
    if not isLobbed then
        TryBoostFlatEnemyProjectile(proj, pData)
    end

    -- 3. 无论平飞弹还是抛射弹，统一同步柯罗诺斯全局时间倍率（同步缩放速度与重力，抛物线轨迹不变）
    SyncEnemyProjectileTimeScale(proj, pData)
end
mod:AddCallback(ModCallbacks.MC_POST_PROJECTILE_UPDATE, mod.OnProjectileUpdate)

-- 精准接管弹反子弹的命中结算
function mod:OnPreProjectileCollision(proj, collider, low)
    local pData = proj:GetData()
    if not pData.kzDeflected then
        return nil
    end

    if collider.Type == EntityType.ENTITY_PLAYER then
        return true
    end

    if pData.kzAlreadyHit then
        return true
    end

    local owner = pData.kzDeflectOwner or Isaac.GetPlayer(0)
    local isEnemy = collider:IsVulnerableEnemy() and not collider:IsDead()
    local isFire = (collider.Type == EntityType.ENTITY_FIREPLACE)
        and collider.HitPoints > 1.0
        and IsSlashableFireplaceVariant(collider.Variant)

    if isEnemy or isFire then
        pData.kzAlreadyHit = true
        local finalDmg = pData.kzDeflectDamage

        if CONFIG.PARRY.ENABLE_MULTI_HIT_DECAY and isEnemy and owner and IsZero(owner) then
            local zData = GetZeroData(owner)
            local key = tostring(pData.kzDeflectSlashId) .. "_" .. tostring(GetPtrHash(collider))
            local count = zData.multiHitTracker[key] or 0
            zData.multiHitTracker[key] = count + 1
            if count > 0 then
                finalDmg = finalDmg * (CONFIG.PARRY.MULTI_HIT_DECAY_FACTOR ^ count)
            end
        end

        collider:TakeDamage(finalDmg, 0, EntityRef(owner), 0)
        proj:Die()
        return true
    end

    return nil
end
mod:AddCallback(ModCallbacks.MC_PRE_PROJECTILE_COLLISION, mod.OnPreProjectileCollision)

-- ============================================================================
-- 角色运动子帧更新（60Hz）：零号专属地面制动 + 柯罗诺斯 1:1 移速同步减速
-- ============================================================================
local function GetMoveInputVector(player)
    local idx = player.ControllerIndex
    local dx = Input.GetActionValue(ButtonAction.ACTION_RIGHT, idx) - Input.GetActionValue(ButtonAction.ACTION_LEFT, idx)
    local dy = Input.GetActionValue(ButtonAction.ACTION_DOWN, idx) - Input.GetActionValue(ButtonAction.ACTION_UP, idx)
    return Vector(dx, dy)
end

-- 在零号脚底刷出一小撮柔和尘埃（起步蹬地 / 180° 急折返视觉微反馈）
local function SpawnZeroFootDust(player, data, pushDir)
    local movCfg = CONFIG.MOVEMENT
    if not movCfg.SPAWN_FOOT_DUST or (data.movDustCooldown or 0) > 0 then
        return
    end
    data.movDustCooldown = movCfg.DUST_COOLDOWN_FRAMES or 14

    local dust = Isaac.Spawn(
        EntityType.ENTITY_EFFECT,
        EffectVariant.DUST_CLOUD,
        0,
        player.Position + Vector(0, 2),
        (-pushDir) * 1.15,
        player
    ):ToEffect()
    if dust then
        local s = movCfg.DUST_SCALE or 0.32
        dust.SpriteScale = Vector(s, s)
        dust.Color = Color(0.95, 0.95, 1.0, movCfg.DUST_ALPHA or 0.38, 0, 0, 0)
        dust.Timeout = 10
        dust.DepthOffset = -15
    end
end

function mod:OnPlayerUpdate(player)
    if not IsZero(player) then
        return
    end
    if not player:AreControlsEnabled() then
        return
    end

    local data = GetZeroData(player)
    local timeScale = GetCurrentGlobalTimeScale()
    local baseWalkMax = player.MoveSpeed * 4.2 + 0.75
    local walkMax = chronos.active and (baseWalkMax * timeScale) or baseWalkMax

    if data.movDustCooldown > 0 then
        data.movDustCooldown = data.movDustCooldown - 1
    end

    -- 1. 零号专属四阶段地面移动曲线（爆发蹬地过冲 + 保速丝滑过弯 + 180° 急刹反冲 + 柔和急停）
    local movCfg = CONFIG.MOVEMENT
    if movCfg.ENABLED and (not player.CanFly or movCfg.APPLY_WHEN_FLYING) then
        local moveInput = GetMoveInputVector(player)
        local vel = player.Velocity
        local curSpeed = vel:Length()
        local snapSq = movCfg.STOP_SNAP_SPEED * movCfg.STOP_SNAP_SPEED

        -- 若受到爆炸/撞击等外部强击退（远超正常步行峰值），暂不强行接管，保留物理受击手感
        if curSpeed <= walkMax * 1.48 then
            if moveInput:LengthSquared() < 0.01 then
                -- 阶段 4：松手柔和急停（约 6~7 子帧 ≈ 0.10s 干净收束，告别“断电卡死”）
                data.movWasMoving = false
                data.movWasReversing = false
                data.movBurstFrames = 0.0
                vel = vel * movCfg.STOP_DECEL_MULT
                if vel:LengthSquared() <= snapSq then
                    vel = Vector.Zero
                end
                player.Velocity = vel
            else
                local desiredDir = moveInput:Normalized()
                local isFreshStart = (not data.movWasMoving) or (curSpeed < walkMax * 0.25)

                -- 触发起步蹬地爆发脉冲（冲至 1.15× 后在 ~0.16s 内平滑回落至 1.00×）
                if isFreshStart and curSpeed < walkMax * 0.45 then
                    data.movBurstTotal = math.max(2.0, movCfg.STARTUP_BURST_FRAMES or 10)
                    data.movBurstFrames = data.movBurstTotal
                    data.movBurstPeak = movCfg.STARTUP_OVERSHOOT or 1.15
                    data.movWasReversing = false
                    SpawnZeroFootDust(player, data, desiredDir)
                end
                data.movWasMoving = true

                -- 计算当前爆发过冲倍率（二次缓出平滑回落至 1.00）
                local burstMult = 1.0
                if data.movBurstFrames > 0.001 then
                    local t = math.max(0.0, math.min(1.0, data.movBurstFrames / math.max(1.0, data.movBurstTotal)))
                    burstMult = 1.0 + (data.movBurstPeak - 1.0) * (t * t)
                    data.movBurstFrames = math.max(0.0, data.movBurstFrames - (chronos.active and timeScale or 1.0))
                end

                local targetSpeed = walkMax * burstMult

                if curSpeed < walkMax * 0.20 then
                    -- 阶段 1：低速/起步段，高加速迅速蹬地拉起
                    local accel = movCfg.STARTUP_ACCEL or 0.42
                    local targetVel = desiredDir * targetSpeed
                    vel = vel + (targetVel - vel) * accel
                    if data.movWasReversing then
                        data.movWasReversing = false
                        data.movBurstTotal = math.max(2.0, movCfg.TURNAROUND_BURST_FRAMES or 8)
                        data.movBurstFrames = data.movBurstTotal
                        data.movBurstPeak = movCfg.TURNAROUND_OVERSHOOT or 1.10
                        SpawnZeroFootDust(player, data, desiredDir)
                    end
                else
                    local velDir = vel / curSpeed
                    local cosAngle = velDir:Dot(desiredDir)

                    if cosAngle < (movCfg.TURNAROUND_COS or -0.34) then
                        -- 阶段 3：180° 急折返（高反推平滑穿过零速，越过零点触发反冲小爆发）
                        if not data.movWasReversing then
                            data.movWasReversing = true
                            SpawnZeroFootDust(player, data, desiredDir)
                        end
                        local turnAccel = movCfg.TURNAROUND_ACCEL or 0.36
                        local targetVel = desiredDir * targetSpeed
                        vel = vel + (targetVel - vel) * turnAccel
                        if vel:Dot(desiredDir) > 0 then
                            data.movWasReversing = false
                            data.movBurstTotal = math.max(2.0, movCfg.TURNAROUND_BURST_FRAMES or 8)
                            data.movBurstFrames = data.movBurstTotal
                            data.movBurstPeak = movCfg.TURNAROUND_OVERSHOOT or 1.10
                        end
                    else
                        -- 阶段 2：巡航与 <=110° 拐弯（保速重定向，不砍侧向速度，丝滑满速过弯）
                        data.movWasReversing = false
                        local steer = movCfg.TURN_STEER or 0.36
                        local blended = velDir * (1.0 - steer) + desiredDir * steer
                        local newDir = blended:LengthSquared() > 0.0001 and blended:Normalized() or desiredDir
                        local speedAccel = (data.movBurstFrames > 0.001) and (movCfg.STARTUP_ACCEL or 0.42) or (movCfg.CRUISE_ACCEL or 0.28)
                        local newSpeed = curSpeed + (targetSpeed - curSpeed) * speedAccel
                        vel = newDir * newSpeed
                    end
                end

                player.Velocity = vel
            end
        end
    end

    -- 2. 柯罗诺斯开启时，零号移速严格按当前时间倍率 1:1 同步变慢（含轻微爆发峰值容差）
    if chronos.active then
        local peakAllowance = (data.movBurstFrames > 0.001) and (data.movBurstPeak or 1.0) or 1.0
        local chronosMaxSpeed = baseWalkMax * timeScale * peakAllowance
        local curSpeed = player.Velocity:Length()
        if curSpeed > chronosMaxSpeed then
            player.Velocity = player.Velocity:Normalized() * chronosMaxSpeed
        end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_PLAYER_UPDATE, mod.OnPlayerUpdate)

-- ============================================================================
-- 跨房间、下层回满与存读档生命周期
-- ============================================================================
function mod:OnNewRoom()
    throwableState.activeList = {}
    chronosDimmedGrids = {}
    chronosWallDimmerEffect = nil
    if chronos.active then
        game:GetRoom():SetBrokenWatchState(1)
        ApplyChronosWorldDimming()
    end
    for i = 0, game:GetNumPlayers() - 1 do
        local p = Isaac.GetPlayer(i)
        if IsZero(p) then
            local zData = GetZeroData(p)
            zData.multiHitTracker = {}
            zData.iaidoVisuals = {}
            zData.iaidoAiming = false
            zData.iaidoArmed = false
            zData.iaidoPendingDash = nil
        end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_NEW_ROOM, mod.OnNewRoom)

-- 进入新的一层：柯罗诺斯能量自动充满（清理房间不补充）
function mod:OnNewLevel()
    if not HasZeroInRun() or not CONFIG.CHRONOS.ENABLED then
        return
    end
    chronos.energy = GetChronosMaxCapacity()
end
mod:AddCallback(ModCallbacks.MC_POST_NEW_LEVEL, mod.OnNewLevel)

function mod:OnPreGameExit(shouldSave)
    if chronos.active then
        SetChronosActive(false)
    end
    if shouldSave then
        local payload = string.format("%d,%d,%.3f,%d", chronos.level, chronos.xp, chronos.energy, throwableState.count)
        mod:SaveData(payload)
    end
end
mod:AddCallback(ModCallbacks.MC_PRE_GAME_EXIT, mod.OnPreGameExit)

function mod:OnGameStart(isContinued)
    wasMouseDown = Input.IsMouseBtnPressed(CONFIG.INPUT.MOUSE_BUTTON)
    latchedClick = false
    wasRightMouseDown = Input.IsMouseBtnPressed(CONFIG.THROWABLE.MOUSE_BUTTON)
    latchedRightClick = false
    chronos.active = false
    chronos.levelUpToastFrames = 0
    throwableState.activeList = {}
    throwableState.cooldown = 0.0
    throwableState.gainFlashFrames = 0
    debugOverrides.tears = nil
    debugOverrides.tearScale = nil
    debugOverrides.bodyScale = nil
    debugOverrides.pendingCacheFlags = CacheFlag.CACHE_FIREDELAY

    if isContinued and mod:HasData() then
        local raw = mod:LoadData()
        local lv, xp, en, tc = string.match(raw, "^(%d+),(%d+),([%d%.]+),?(%d*)$")
        if lv and xp and en then
            chronos.level = math.max(1, math.min(GetChronosMaxLevel(), tonumber(lv)))
            chronos.xp = math.max(0, tonumber(xp))
            chronos.energy = math.max(0.0, math.min(GetChronosMaxCapacity(), tonumber(en)))
            if tc and tc ~= "" then
                local loadedCount = tonumber(tc) or CONFIG.THROWABLE.STARTING_COUNT
                local maxCap = CONFIG.THROWABLE.MAX_COUNT
                throwableState.count = (maxCap and maxCap >= 0) and math.min(maxCap, loadedCount) or loadedCount
            else
                throwableState.count = CONFIG.THROWABLE.STARTING_COUNT
            end
            return
        end
    end

    chronos.level = 1
    chronos.xp = 0
    chronos.energy = GetChronosMaxCapacity()
    throwableState.count = CONFIG.THROWABLE.STARTING_COUNT
end
mod:AddCallback(ModCallbacks.MC_POST_GAME_STARTED, mod.OnGameStart)

-- 零号固有射速修正（×0.75）+ 控制台调试覆写（kz tears 直接按目标数值覆盖并突破 5.00 软上限）
function mod:OnEvaluateCache(player, cacheFlag)
    if not IsZero(player) then
        return
    end
    if cacheFlag == CacheFlag.CACHE_FIREDELAY then
        if debugOverrides.tears ~= nil then
            local targetTps = math.max(0.1, math.min(120.0, debugOverrides.tears))
            player.MaxFireDelay = math.max(-0.75, (30.0 / targetTps) - 1.0)
        else
            local mult = CONFIG.SLASH.INNATE_TEARS_MULT or 1.0
            if math.abs(mult - 1.0) > 0.0001 then
                local curTps = 30.0 / math.max(0.25, player.MaxFireDelay + 1.0)
                local effTps = math.max(0.1, math.min(120.0, curTps * mult))
                player.MaxFireDelay = math.max(-0.75, (30.0 / effTps) - 1.0)
            end
        end
    elseif cacheFlag == CacheFlag.CACHE_SIZE and debugOverrides.bodyScale ~= nil then
        local s = math.max(0.1, math.min(5.0, debugOverrides.bodyScale))
        player.SpriteScale = Vector(s, s)
    end
end
mod:AddCallback(ModCallbacks.MC_EVALUATE_CACHE, mod.OnEvaluateCache)

-- 标记下一逻辑帧安全刷新零号的调试属性缓存（避免在 MC_EXECUTE_CMD 内重入 EvaluateItems）
local function QueueZeroDebugCache(cacheFlags)
    debugOverrides.pendingCacheFlags = (debugOverrides.pendingCacheFlags or 0) | cacheFlags
end

-- 生成当前零号射速/尺寸精确状态摘要（必须严格纯 ASCII：原版控制台字体渲染非 ASCII UTF-8 中文会触发 C++ 崩溃）
local function FormatZeroStatSummary()
    local target = nil
    local numPlayers = game:GetNumPlayers()
    if numPlayers and numPlayers > 0 then
        for i = 0, numPlayers - 1 do
            local p = Isaac.GetPlayer(i)
            if IsZero(p) then
                target = p
                break
            end
        end
    end
    if not target then
        return "[KatanaZero] No Zero player in current run"
    end

    local effMaxFireDelay = target.MaxFireDelay
    if debugOverrides.tears ~= nil then
        local targetTps = math.max(0.1, math.min(120.0, debugOverrides.tears))
        effMaxFireDelay = math.max(-0.75, (30.0 / targetTps) - 1.0)
    end
    local tps = 30.0 / math.max(0.25, effMaxFireDelay + 1.0)

    -- 用预期 MaxFireDelay 计算显示值（无需在控制台回调里立刻 EvaluateItems）
    local savedDelay = target.MaxFireDelay
    target.MaxFireDelay = effMaxFireDelay
    local slashCd = ComputeSlashCooldown(target)
    local iaidoFrames = ComputeIaidoLockoutFrames(target)
    target.MaxFireDelay = savedDelay

    local rawBody = debugOverrides.bodyScale or ((target.SpriteScale.X + target.SpriteScale.Y) * 0.5)
    local baseNormTear = 1.0
    local okTp, tp = pcall(function()
        return target:GetTearHitParams(WeaponType.WEAPON_TEARS, 1.0, 1, nil)
    end)
    if okTp and tp and tp.TearScale and tp.TearScale > 0 then
        baseNormTear = tp.TearScale / 1.015
    end
    local effNormTear = debugOverrides.tearScale or baseNormTear

    local bodyScale = CONFIG.SLASH.ALLOW_SHRINK_BELOW_BASE and math.max(0.05, rawBody) or math.max(1.0, rawBody)
    local tearScale = CONFIG.SLASH.ALLOW_SHRINK_BELOW_BASE and math.max(0.05, effNormTear) or math.max(1.0, effNormTear)
    local sizeMult = math.max(CONFIG.SLASH.MIN_SIZE_MULT, math.min(CONFIG.SLASH.MAX_SIZE_MULT, bodyScale * tearScale))
    local radius = CONFIG.SLASH.HIT_RADIUS * sizeMult

    return string.format(
        "[KZ] Tears=%.2f/s (MaxFireDelay=%.2f, InnateMult=%.2fx) | SlashCD=%.1ff(%.2fs) | IaidoCD=%.1ff(%.2fs)\n"
            .. "[KZ] TearSize=%.2fx (override=%s) | Body=%.2fx | FinalSize=%.2fx [min=%.2f, max=%.2f] | Radius=%.1fpx (base=%.0fpx)",
        tps, effMaxFireDelay, CONFIG.SLASH.INNATE_TEARS_MULT or 1.0,
        slashCd, slashCd / 30.0,
        iaidoFrames, iaidoFrames / 30.0,
        effNormTear, debugOverrides.tearScale and string.format("%.2fx", debugOverrides.tearScale) or "off",
        rawBody,
        sizeMult, CONFIG.SLASH.MIN_SIZE_MULT, CONFIG.SLASH.MAX_SIZE_MULT,
        radius, CONFIG.SLASH.HIT_RADIUS
    )
end

-- 控制台调试命令（注意：原版控制台仅支持纯 ASCII 输出且通过 Isaac.ConsoleOutput 打印后 return nil）
function mod:OnExecuteCmd(cmd, params)
    if string.lower(cmd or "") ~= "kz" then
        return
    end

    local args = {}
    for token in string.gmatch(params or "", "%S+") do
        table.insert(args, string.lower(token))
    end

    local sub = args[1]
    if (not sub) or sub == "status" or sub == "help" then
        Isaac.ConsoleOutput(
            FormatZeroStatSummary()
                .. "\n[KZ] Usage: kz tears <0.1~120|reset> | kz size <mult|reset> | kz body <mult|reset> | kz set <tears> <size> | kz reset\n"
        )
        return
    end

    if sub == "tears" then
        if args[2] == "reset" or args[2] == "off" then
            debugOverrides.tears = nil
            QueueZeroDebugCache(CacheFlag.CACHE_FIREDELAY)
            Isaac.ConsoleOutput("[KZ] Tears override cleared.\n" .. FormatZeroStatSummary() .. "\n")
            return
        end
        local val = tonumber(args[2])
        if not val or val <= 0 then
            Isaac.ConsoleOutput("[KZ] Usage: kz tears <0.1~120|reset> (bypasses 5.00 soft cap)\n")
            return
        end
        debugOverrides.tears = math.max(0.1, math.min(120.0, val))
        QueueZeroDebugCache(CacheFlag.CACHE_FIREDELAY)
        Isaac.ConsoleOutput(string.format("[KZ] Uncapped Tears set to %.2f/s\n", debugOverrides.tears) .. FormatZeroStatSummary() .. "\n")
        return

    elseif sub == "size" then
        if args[2] == "reset" or args[2] == "off" then
            debugOverrides.tearScale = nil
            Isaac.ConsoleOutput("[KZ] TearSize override cleared.\n" .. FormatZeroStatSummary() .. "\n")
            return
        end
        local val = tonumber(args[2])
        if not val or val <= 0 then
            Isaac.ConsoleOutput("[KZ] Usage: kz size <mult|reset> (1.0=base, 0.5=half)\n")
            return
        end
        debugOverrides.tearScale = math.max(0.05, math.min(10.0, val))
        Isaac.ConsoleOutput(string.format("[KZ] TearSize mult set to %.2fx\n", debugOverrides.tearScale) .. FormatZeroStatSummary() .. "\n")
        return

    elseif sub == "body" then
        if args[2] == "reset" or args[2] == "off" then
            debugOverrides.bodyScale = nil
            QueueZeroDebugCache(CacheFlag.CACHE_SIZE)
            Isaac.ConsoleOutput("[KZ] BodyScale override cleared.\n" .. FormatZeroStatSummary() .. "\n")
            return
        end
        local val = tonumber(args[2])
        if not val or val <= 0 then
            Isaac.ConsoleOutput("[KZ] Usage: kz body <mult|reset> (1.0=base, 0.5=half)\n")
            return
        end
        debugOverrides.bodyScale = math.max(0.1, math.min(5.0, val))
        QueueZeroDebugCache(CacheFlag.CACHE_SIZE)
        Isaac.ConsoleOutput(string.format("[KZ] BodyScale mult set to %.2fx\n", debugOverrides.bodyScale) .. FormatZeroStatSummary() .. "\n")
        return

    elseif sub == "set" then
        local tVal = tonumber(args[2])
        local sVal = tonumber(args[3])
        if not tVal or tVal <= 0 or not sVal or sVal <= 0 then
            Isaac.ConsoleOutput("[KZ] Usage: kz set <tears 0.1~120> <size mult>\n")
            return
        end
        debugOverrides.tears = math.max(0.1, math.min(120.0, tVal))
        debugOverrides.tearScale = math.max(0.05, math.min(10.0, sVal))
        QueueZeroDebugCache(CacheFlag.CACHE_FIREDELAY)
        Isaac.ConsoleOutput(
            string.format("[KZ] Set Tears=%.2f/s (uncapped), TearSize=%.2fx\n", debugOverrides.tears, debugOverrides.tearScale)
                .. FormatZeroStatSummary() .. "\n"
        )
        return

    elseif sub == "reset" then
        debugOverrides.tears = nil
        debugOverrides.tearScale = nil
        debugOverrides.bodyScale = nil
        QueueZeroDebugCache(CacheFlag.CACHE_FIREDELAY | CacheFlag.CACHE_SIZE)
        Isaac.ConsoleOutput("[KZ] All overrides cleared.\n" .. FormatZeroStatSummary() .. "\n")
        return
    end

    Isaac.ConsoleOutput("[KZ] Unknown subcommand: " .. tostring(sub) .. "\n[KZ] Usage: kz tears <val|reset> | kz size <mult|reset> | kz body <mult|reset> | kz set <tears> <size> | kz reset | kz status\n")
end
mod:AddCallback(ModCallbacks.MC_EXECUTE_CMD, mod.OnExecuteCmd)

-- ============================================================================
-- 程序化 60Hz 动态扫掠刀光渲染
-- ============================================================================
local function RenderProceduralSlashArc(player, slashInfo, worldToScreenScale)
    local visCfg = CONFIG.VISUAL
    local t = slashInfo.renderAge / slashInfo.totalRenderFrames
    if t >= 1.0 then
        return
    end

    local originWorld = player.Position + Vector(0, visCfg.SLASH_Y_OFFSET)
    local screenOrigin = Isaac.WorldToScreen(originWorld)
    local baseAngle = slashInfo.dir:GetAngleDegrees()
    local arc = slashInfo.arc
    local halfArc = arc * 0.5
    local screenRadius = slashInfo.radius * visCfg.SLASH_RADIUS_VISUAL_MULT * worldToScreenScale

    if (not visCfg.USE_PROCEDURAL_ARC) or (not sliceSprite:IsLoaded()) or sliceSprite:GetAnimation() == "" then
        local animFrame = math.min(5, math.floor(t * 6))
        fallbackSlashSprite:SetFrame("Slash", animFrame)
        fallbackSlashSprite.FlipX = false
        fallbackSlashSprite.FlipY = false
        fallbackSlashSprite.Rotation = baseAngle
        local fbScale = 1.1 * (slashInfo.sizeMult or 1.0)
        fallbackSlashSprite.Scale = Vector(fbScale, fbScale)
        fallbackSlashSprite:Render(screenOrigin, Vector.Zero, Vector.Zero)
        return
    end

    local headU = math.min(1.0, t * visCfg.SWEEP_SPEED_MULT)
    local tailStart = visCfg.TAIL_START_RATIO
    local tailU = math.max(0.0, (t - tailStart) / math.max(0.1, 1.0 - tailStart))
    local fadeOut = 1.0 - math.max(0.0, (t - 0.55) / 0.45)

    local sliceCount = math.max(6, visCfg.SLICE_COUNT)
    local stepDeg = arc / sliceCount
    local stepRad = math.rad(stepDeg)
    local baseScaleX = screenRadius / 64.0
    local baseScaleY = math.max(0.55, (stepRad * screenRadius) / 6.5)

    local startAngle = baseAngle - slashInfo.parity * halfArc
    local sweepSpan = slashInfo.parity * arc

    sliceSprite:SetFrame("Idle", 0)
    sliceSprite.FlipX = false
    sliceSprite.FlipY = false

    for i = 0, sliceCount do
        local u = i / sliceCount
        if u <= headU and u >= tailU then
            local span = math.max(0.06, headU - tailU)
            local trailFactor = (u - tailU) / span
            local alpha = (trailFactor ^ 1.25) * fadeOut

            if alpha > 0.02 then
                local angleDeg = startAngle + sweepSpan * u
                local tipScaleX = baseScaleX * (0.88 + 0.12 * trailFactor)
                local tipScaleY = baseScaleY * (0.75 + 0.35 * trailFactor)

                sliceSprite.Rotation = angleDeg
                sliceSprite.Scale = Vector(tipScaleX, tipScaleY)

                if trailFactor > 0.80 then
                    if slashInfo.tint then
                        local c = slashInfo.tint
                        sliceSprite.Color = Color(
                            math.min(1.0, 0.55 + c[1] * 0.45),
                            math.min(1.0, 0.55 + c[2] * 0.45),
                            math.min(1.0, 0.55 + c[3] * 0.45),
                            alpha, c[1] * 0.25, c[2] * 0.25, c[3] * 0.25
                        )
                    else
                        sliceSprite.Color = Color(1.0, 1.0, 1.0, alpha, 0.25, 0.25, 0.25)
                    end
                else
                    if slashInfo.tint then
                        local c = slashInfo.tint
                        sliceSprite.Color = Color(c[1], c[2], c[3], alpha * 0.94, c[1] * 0.10, c[2] * 0.10, c[3] * 0.10)
                    else
                        sliceSprite.Color = Color(0.75, 0.96, 1.0, alpha * 0.92, 0.0, 0.08, 0.14)
                    end
                end

                sliceSprite:Render(screenOrigin, Vector.Zero, Vector.Zero)
            end
        end
    end
end

-- ============================================================================
-- 柯罗诺斯滤镜、右下角 HUD 与脚下低电量警告渲染
-- ============================================================================
local function RenderChronosOverlayAndHUD()
    if not CONFIG.CHRONOS.ENABLED then
        return
    end

    local cfg = CONFIG.CHRONOS
    local screenW = Isaac.GetScreenWidth()
    local screenH = Isaac.GetScreenHeight()
    local hasPixel = chronosPixelSprite:IsLoaded() and chronosPixelSprite:GetAnimation() ~= ""

    -- 1. 可选全屏滤镜（默认 TINT_ALPHA = 0.0，保持敌人与零号 100% 原始亮度，视觉氛围交给分层压暗）
    if chronos.active and hasPixel and cfg.TINT_ALPHA > 0.001 then
        chronosPixelSprite.Color = Color(0.04, 0.52, 0.88, cfg.TINT_ALPHA, 0, 0, 0)
        chronosPixelSprite.Scale = Vector(screenW / 2, screenH / 2)
        chronosPixelSprite:Render(Vector(0, 0), Vector.Zero, Vector.Zero)
    end

    if not game:GetHUD():IsVisible() then
        return
    end

    local isLowEnergy = chronos.energy < cfg.LOW_ENERGY_WARNING_SECONDS

    -- 2. 升级瞬间的角色头顶浮字提示
    if chronos.levelUpToastFrames > 0 then
        local p0 = Isaac.GetPlayer(0)
        if p0 then
            local alpha = math.min(1.0, chronos.levelUpToastFrames / 25.0)
            local lift = (120 - chronos.levelUpToastFrames) * 0.12
            local toastPos = Isaac.WorldToScreen(p0.Position + Vector(0, -34)) - Vector(0, lift)
            Isaac.RenderScaledText(chronos.levelUpToastText, toastPos.X - 34, toastPos.Y, 0.55, 0.55, 0.55, 0.98, 1.0, alpha)
        end
    end

    -- 4. 右下角卡牌/胶囊槽上方的常驻柯罗诺斯 HUD（药瓶图标 + 能量槽 + 等级倍率）
    local hudOffset = Options and Options.HUDOffset or 0
    local anchorX = screenW - 92 - (20 * hudOffset) + cfg.HUD_OFFSET_X
    local anchorY = screenH - 54 - (12 * hudOffset) + cfg.HUD_OFFSET_Y

    -- 药瓶图标
    if chronosVialSprite:IsLoaded() and chronosVialSprite:GetAnimation() ~= "" then
        local vialScale = chronos.active and 1.12 or 1.0
        chronosVialSprite.Scale = Vector(vialScale, vialScale)
        if isLowEnergy then
            chronosVialSprite.Color = Color(1.0, 0.55, 0.55, 0.95, 0, 0, 0)
        else
            chronosVialSprite.Color = Color(1.0, 1.0, 1.0, 0.95, 0, 0, 0)
        end
        chronosVialSprite:Render(Vector(anchorX + 9, anchorY + 6), Vector.Zero, Vector.Zero)
    end

    -- 能量条
    local barX = anchorX + 21
    local barY = anchorY + 7
    local barW = 58
    local barH = 6
    local maxCap = GetChronosMaxCapacity()
    local ratio = math.max(0.0, math.min(1.0, chronos.energy / maxCap))

    if hasPixel then
        -- 黑色描边底框
        chronosPixelSprite.Color = Color(0.06, 0.09, 0.14, 0.88, 0, 0, 0)
        chronosPixelSprite.Scale = Vector((barW + 2) / 2, (barH + 2) / 2)
        chronosPixelSprite:Render(Vector(barX - 1, barY - 1), Vector.Zero, Vector.Zero)

        -- 能量填充色
        if isLowEnergy then
            chronosPixelSprite.Color = Color(0.95, 0.28, 0.25, 0.95, 0, 0, 0)
        elseif chronos.active then
            chronosPixelSprite.Color = Color(0.55, 0.98, 1.0, 1.0, 0, 0, 0)
        else
            chronosPixelSprite.Color = Color(0.08, 0.78, 0.98, 0.95, 0, 0, 0)
        end
        chronosPixelSprite.Scale = Vector((barW * ratio) / 2, barH / 2)
        chronosPixelSprite:Render(Vector(barX, barY), Vector.Zero, Vector.Zero)
    end

    -- 等级与时间倍率文字（如 LV.1 0.12x / MAX 0.35x）
    local maxLv = GetChronosMaxLevel()
    local scaleVal = GetChronosLevelTimeScale(chronos.level)
    local headerText
    if chronos.level >= maxLv then
        headerText = string.format("MAX %.2fx", scaleVal)
    else
        headerText = string.format("LV.%d %.2fx", chronos.level, scaleVal)
    end
    local tr, tg, tb = 0.72, 0.95, 1.0
    if chronos.level >= maxLv then
        tr, tg, tb = 1.0, 0.92, 0.45
    elseif isLowEnergy then
        tr, tg, tb = 1.0, 0.45, 0.40
    end
    Isaac.RenderScaledText(headerText, barX, barY - 8, 0.5, 0.5, tr, tg, tb, 0.95)

    -- 剩余秒数小字
    local secText = string.format("%.1fs", chronos.energy)
    Isaac.RenderScaledText(secText, barX + barW - 14, barY + 7, 0.45, 0.45, 0.85, 0.92, 0.98, 0.85)
end

-- ============================================================================
-- 飞行中的右键投掷物与右下角柯罗诺斯药瓶旁 HUD 渲染（上方图标 + 下方数字）
-- ============================================================================
local function RenderThrowablesAndHUD()
    if not CONFIG.THROWABLE.ENABLED then
        return
    end

    local tCfg = CONFIG.THROWABLE
    local hasKunai = kunaiSprite:IsLoaded() and kunaiSprite:GetAnimation() ~= ""
    local yOff = Vector(0, tCfg.RENDER_Y_OFFSET)

    -- 1. 绘制所有飞行中的飞刀与拖尾残影
    for _, knife in ipairs(throwableState.activeList) do
        local angle = knife.dir:GetAngleDegrees()
        if hasKunai then
            kunaiSprite:SetFrame("Idle", 0)
            kunaiSprite.FlipX = false
            kunaiSprite.FlipY = false
            kunaiSprite.Rotation = angle

            -- 拖尾残影
            for ti = #knife.trail, 2, -1 do
                local trailRatio = 1.0 - ((ti - 1) / math.max(1, #knife.trail))
                local trailPos = Isaac.WorldToScreen(knife.trail[ti] + yOff)
                local sc = tCfg.SPRITE_SCALE * (0.75 + 0.25 * trailRatio)
                kunaiSprite.Scale = Vector(sc, sc)
                kunaiSprite.Color = Color(0.45, 0.95, 1.0, 0.42 * trailRatio, 0.1, 0.35, 0.45)
                kunaiSprite:Render(trailPos, Vector.Zero, Vector.Zero)
            end

            -- 飞刀本体
            local headPos = Isaac.WorldToScreen(knife.pos + yOff)
            kunaiSprite.Scale = Vector(tCfg.SPRITE_SCALE, tCfg.SPRITE_SCALE)
            kunaiSprite.Color = Color(1.0, 1.0, 1.0, 1.0, 0, 0, 0)
            kunaiSprite:Render(headPos, Vector.Zero, Vector.Zero)
        else
            -- 未重启载入新贴图前的兜底可见绘制
            local headPos = Isaac.WorldToScreen(knife.pos + yOff)
            Isaac.RenderScaledText(">>", headPos.X - 4, headPos.Y - 4, 0.65, 0.65, 0.6, 1.0, 1.0, 1.0)
        end
    end

    -- 2. 右下角柯罗诺斯药瓶左侧：上方飞刀图标 + 下方居中两位数计数
    if not game:GetHUD():IsVisible() then
        return
    end

    local screenW = Isaac.GetScreenWidth()
    local screenH = Isaac.GetScreenHeight()
    local hudOffset = Options and Options.HUDOffset or 0
    local chronosCfg = CONFIG.CHRONOS
    local chronosAnchorX = screenW - 92 - (20 * hudOffset) + chronosCfg.HUD_OFFSET_X
    local chronosAnchorY = screenH - 54 - (12 * hudOffset) + chronosCfg.HUD_OFFSET_Y

    -- 与柯罗诺斯药瓶（位于 chronosAnchorX + 9, chronosAnchorY + 6）保持清晰间距并纵向上下对齐
    local centerX = chronosAnchorX - 13 + tCfg.HUD_OFFSET_X
    local iconY = chronosAnchorY + 1 + tCfg.HUD_OFFSET_Y

    if throwableHudSprite:IsLoaded() and throwableHudSprite:GetAnimation() ~= "" then
        throwableHudSprite.Scale = Vector(1.0, 1.0)
        if throwableState.count <= 0 then
            throwableHudSprite.Color = Color(0.65, 0.65, 0.7, 0.7, 0, 0, 0)
        else
            throwableHudSprite.Color = Color(1.0, 1.0, 1.0, 0.95, 0, 0, 0)
        end
        throwableHudSprite:Render(Vector(centerX, iconY), Vector.Zero, Vector.Zero)
    end

    local countText = string.format("%02d", throwableState.count)
    local tr, tg, tb = 1.0, 1.0, 1.0
    if throwableState.gainFlashFrames > 0 then
        tr, tg, tb = 0.55, 0.98, 1.0
    elseif throwableState.count <= 0 then
        tr, tg, tb = 0.65, 0.65, 0.7
    end
    hudCounterFont:DrawString(countText, centerX - 12, iconY + 7, KColor(tr, tg, tb, 1.0), 24, true)
end

-- ============================================================================
-- 居合斩瞄准预览线、瞬移直线刀光与脚下红色缩短收刀进度条渲染
-- ============================================================================
local function RenderIaidoVisualsAndBar(isPaused, renderStep)
    if not CONFIG.IAIDO.ENABLED then
        return false
    end

    local hasPixel = chronosPixelSprite:IsLoaded() and chronosPixelSprite:GetAnimation() ~= ""
    local iCfg = CONFIG.IAIDO
    local anyLockedOut = false

    for i = 0, game:GetNumPlayers() - 1 do
        local player = Isaac.GetPlayer(i)
        if IsZero(player) then
            local data = GetZeroData(player)

            -- 1. 瞄准预览线与实时安全落点标记
            if data.iaidoAiming and hasPixel then
                local targetPos, aimDir, isCancel = ComputeIaidoTarget(player)
                data.iaidoTargetPos = targetPos
                data.iaidoAimDir = aimDir
                data.iaidoCancel = isCancel

                local yOff = Vector(0, CONFIG.VISUAL.SLASH_Y_OFFSET)
                local startScreen = Isaac.WorldToScreen(player.Position + yOff)
                local endScreen = Isaac.WorldToScreen(targetPos + yOff)

                if not isCancel then
                    local deltaScreen = endScreen - startScreen
                    local len = deltaScreen:Length()
                    local angle = deltaScreen:GetAngleDegrees()

                    -- 外层青蓝光晕引导线
                    chronosPixelSprite.Rotation = angle
                    chronosPixelSprite.Color = Color(0.2, 0.9, 1.0, 0.35, 0, 0, 0)
                    chronosPixelSprite.Scale = Vector(len / 2.0, 2.2)
                    chronosPixelSprite:Render(startScreen, Vector.Zero, Vector.Zero)

                    -- 内芯纯白瞄准线
                    chronosPixelSprite.Color = Color(1.0, 1.0, 1.0, 0.85, 0, 0, 0)
                    chronosPixelSprite.Scale = Vector(len / 2.0, 0.75)
                    chronosPixelSprite:Render(startScreen, Vector.Zero, Vector.Zero)

                    -- 真实安全落点菱形高亮标记
                    chronosPixelSprite.Rotation = 45
                    chronosPixelSprite.Color = Color(0.55, 1.0, 1.0, 0.95, 0, 0, 0)
                    chronosPixelSprite.Scale = Vector(3.2, 3.2)
                    chronosPixelSprite:Render(endScreen + Vector(0, -3), Vector.Zero, Vector.Zero)
                    chronosPixelSprite.Rotation = 0

                    -- 实时斩杀提示：路径上可被本刀居合直接斩杀的敌人标红，其余敌人不变
                    if (not isPaused) and iCfg.EXECUTE_HINT_ENABLED then
                        local startPos = player.Position
                        local pathHalfW = iCfg.PATH_HALF_WIDTH * (data.iaidoPreviewSizeMult or 1.0)
                        local segCenter = (startPos + targetPos) * 0.5
                        local segHalfLen = (targetPos - startPos):Length() * 0.5
                        local searchR = segHalfLen + pathHalfW + 40
                        local execColor = Color(1.0, 0.22, 0.20, 1.0, 0.55, 0.0, 0.0)

                        for _, ent in ipairs(Isaac.FindInRadius(segCenter, searchR, EntityPartition.ENEMY)) do
                            if ent:IsVulnerableEnemy() and not ent:IsDead() then
                                local hitR = pathHalfW + ent.Size
                                if DistPointToSegmentSq(ent.Position, startPos, targetPos) <= hitR * hitR then
                                    local expectedDmg = ComputeIaidoPreviewDamage(player, ent, startPos, targetPos, aimDir)
                                    if ent.HitPoints <= expectedDmg then
                                        ent:SetColor(execColor, 2, 20, false, false)
                                    end
                                end
                            end
                        end
                    end
                else
                    -- 光标在脚下取消区：角色周围显示柔和暗灰提示点
                    chronosPixelSprite.Rotation = 45
                    chronosPixelSprite.Color = Color(0.65, 0.65, 0.7, 0.55, 0, 0, 0)
                    chronosPixelSprite.Scale = Vector(2.4, 2.4)
                    chronosPixelSprite:Render(startScreen + Vector(0, -2), Vector.Zero, Vector.Zero)
                    chronosPixelSprite.Rotation = 0
                end
            end

            -- 2. 瞬移释放后的直线居合刀光与起点残影
            local vList = data.iaidoVisuals
            for idx = #vList, 1, -1 do
                local v = vList[idx]
                local t = v.renderAge / v.totalRenderFrames
                if t < 1.0 and hasPixel then
                    local alpha = (1.0 - t) * (1.0 - t * 0.4)
                    local yOff = Vector(0, CONFIG.VISUAL.SLASH_Y_OFFSET)
                    local sScreen = Isaac.WorldToScreen(v.startPos + yOff)
                    local eScreen = Isaac.WorldToScreen(v.endPos + yOff)
                    local deltaS = eScreen - sScreen
                    local len = deltaS:Length()
                    local angle = deltaS:GetAngleDegrees()

                    -- 外层宽光痕（触发第二类特效/暴击时同步变色，并随体型/泪弹尺寸同步加粗）
                    local beamWidthMult = v.sizeMult or 1.0
                    chronosPixelSprite.Rotation = angle
                    if v.tint then
                        local c = v.tint
                        chronosPixelSprite.Color = Color(c[1], c[2], c[3], alpha * 0.80, c[1] * 0.25, c[2] * 0.25, c[3] * 0.25)
                    else
                        chronosPixelSprite.Color = Color(0.35, 0.95, 1.0, alpha * 0.75, 0.1, 0.3, 0.4)
                    end
                    chronosPixelSprite.Scale = Vector(len / 2.0, 5.5 * beamWidthMult * (1.0 - t * 0.65))
                    chronosPixelSprite:Render(sScreen, Vector.Zero, Vector.Zero)

                    -- 纯白炽亮刃芯
                    chronosPixelSprite.Color = Color(1.0, 1.0, 1.0, alpha, 0.3, 0.3, 0.3)
                    chronosPixelSprite.Scale = Vector(len / 2.0, 2.2 * beamWidthMult * (1.0 - t * 0.75))
                    chronosPixelSprite:Render(sScreen, Vector.Zero, Vector.Zero)

                    -- 起点菱形闪现残影
                    chronosPixelSprite.Rotation = 45
                    if v.tint then
                        local c = v.tint
                        chronosPixelSprite.Color = Color(c[1], c[2], c[3], alpha * 0.65, 0, 0, 0)
                    else
                        chronosPixelSprite.Color = Color(0.6, 1.0, 1.0, alpha * 0.6, 0, 0, 0)
                    end
                    chronosPixelSprite.Scale = Vector(4.0 * (1.0 - t * 0.5), 4.0 * (1.0 - t * 0.5))
                    chronosPixelSprite:Render(sScreen + Vector(0, -4), Vector.Zero, Vector.Zero)
                    chronosPixelSprite.Rotation = 0
                end
                if not isPaused then
                    v.renderAge = v.renderAge + renderStep
                    if v.renderAge >= v.totalRenderFrames then
                        table.remove(vList, idx)
                    end
                end
            end

            -- 3. 头侧虚空之喉红色蓄力圈（与原版普通蓄力圈位置一致，满圈随冷却递减至 0 后消失）
            if data.iaidoLockout > 0.001 then
                anyLockedOut = true
                if game:GetHUD():IsVisible() then
                    local barSpr = EnsureIaidoChargeBarSprite(data)
                    if barSpr and barSpr:IsLoaded() then
                        local totalLock = math.max(1.0, data.iaidoLockoutTotal or ComputeIaidoLockoutFrames(player))
                        local ratio = math.max(0.0, math.min(1.0, data.iaidoLockout / totalLock))
                        local frame = math.max(0, math.min(100, math.floor(ratio * 100.0 + 0.5)))
                        local screenPos = Isaac.WorldToScreen(player.Position + player.PositionOffset)
                            + Vector(iCfg.LOCKOUT_CHARGEBAR_OFFSET_X, iCfg.LOCKOUT_CHARGEBAR_OFFSET_Y)
                        local s = iCfg.LOCKOUT_CHARGEBAR_SCALE or 1.0
                        barSpr.Scale = Vector(s, s)
                        barSpr:SetFrame("Charging", frame)
                        barSpr:Render(screenPos, Vector.Zero, Vector.Zero)
                    end
                end
            elseif data.iaidoChargeDisappearing then
                local barSpr = EnsureIaidoChargeBarSprite(data)
                if barSpr and barSpr:IsLoaded() then
                    if game:GetHUD():IsVisible() then
                        local screenPos = Isaac.WorldToScreen(player.Position + player.PositionOffset)
                            + Vector(iCfg.LOCKOUT_CHARGEBAR_OFFSET_X, iCfg.LOCKOUT_CHARGEBAR_OFFSET_Y)
                        local s = iCfg.LOCKOUT_CHARGEBAR_SCALE or 1.0
                        barSpr.Scale = Vector(s, s)
                        barSpr:Render(screenPos, Vector.Zero, Vector.Zero)
                    end
                    if not isPaused then
                        data.iaidoDisappearAccum = (data.iaidoDisappearAccum or 0.0) + 0.5
                        while data.iaidoDisappearAccum >= 1.0 do
                            data.iaidoDisappearAccum = data.iaidoDisappearAccum - 1.0
                            barSpr:Update()
                        end
                    end
                    if barSpr:IsFinished("Disappear") then
                        data.iaidoChargeDisappearing = false
                    end
                else
                    data.iaidoChargeDisappearing = false
                end
            end
        end
    end

    return anyLockedOut
end

-- 在 SORTING_DOOR 层统一绘制全屏 80% 暗场遮罩（位于地板/四面墙之上、所有网格实体/敌人/零号/UI 之下）
function mod:OnChronosWallDimmerRender(effect, offset)
    if not chronos.active or not CONFIG.CHRONOS.DIM_WORLD then
        return
    end
    if not effect:GetData().kzChronosWallDimmer then
        return
    end

    local cfg = CONFIG.CHRONOS
    local dimAlpha = math.max(0.0, math.min(1.0, 1.0 - cfg.DIM_FLOOR_WALL_BRIGHTNESS))
    if dimAlpha > 0.001 and chronosPixelSprite:IsLoaded() and chronosPixelSprite:GetAnimation() ~= "" then
        local sw = Isaac.GetScreenWidth()
        local sh = Isaac.GetScreenHeight()
        chronosPixelSprite.Rotation = 0
        chronosPixelSprite.Color = Color(0, 0, 0, dimAlpha, 0, 0, 0)
        chronosPixelSprite.Scale = Vector(sw / 2, sh / 2)
        chronosPixelSprite:Render(Vector(0, 0), Vector.Zero, Vector.Zero)
    end

    -- 大便（GRID_POOP）在引擎逻辑帧 Update 里会自动重置自身 Sprite.Color（适配红/金/彩虹大便），
    -- 因此在渲染阶段（SORTING_DOOR 紧接在网格渲染之前）再补设一次 50% 亮度，确保大便也被准确压暗 50%
    local room = game:GetRoom()
    local obs = cfg.DIM_OBSTACLE_BRIGHTNESS
    local gridSize = room:GetGridSize()
    for i = 0, gridSize - 1 do
        local g = room:GetGridEntity(i)
        if g and g:GetType() == GridEntityType.GRID_POOP then
            local sp = g:GetSprite()
            if sp then
                local orig = chronosDimmedGrids[i] or Color(1, 1, 1, 1, 0, 0, 0)
                sp.Color = ScaleColorBrightness(orig, obs)
            end
        end
    end
end
mod:AddCallback(ModCallbacks.MC_POST_EFFECT_RENDER, mod.OnChronosWallDimmerRender, EffectVariant.EFFECT_NULL)

-- ============================================================================
-- 渲染回调（60Hz）：采样鼠标左右键 + 左键长按居合 + 刀光 + 投掷物 + 柯罗诺斯 HUD + 准星
-- ============================================================================
function mod:OnRender()
    local isPaused = game:IsPaused()
    local isDown = Input.IsMouseBtnPressed(CONFIG.INPUT.MOUSE_BUTTON)
    local leftJustPressed = (not isPaused) and isDown and (not wasMouseDown)
    local leftJustReleased = (not isPaused) and (not isDown) and wasMouseDown
    if leftJustPressed then
        latchedClick = true
    end
    wasMouseDown = isDown

    local isRightDown = Input.IsMouseBtnPressed(CONFIG.THROWABLE.MOUSE_BUTTON)
    if (not isPaused) and isRightDown and (not wasRightMouseDown) then
        latchedRightClick = true
    end
    wasRightMouseDown = isRightDown

    if not HasZeroInRun() then
        return
    end

    -- 居合长按/松开状态机（60Hz 零延迟采样，短按先平A，按住超 0.18s 自动进柯罗诺斯瞄准，松手瞬斩）
    if CONFIG.IAIDO.ENABLED and not isPaused then
        local holdThresholdFrames = math.max(1, math.floor(CONFIG.IAIDO.HOLD_THRESHOLD_SECONDS * 60 + 0.5))
        for i = 0, game:GetNumPlayers() - 1 do
            local player = Isaac.GetPlayer(i)
            if IsZero(player) then
                local data = GetZeroData(player)
                if leftJustPressed and data.iaidoLockout <= 0.001 and player:AreControlsEnabled() then
                    data.iaidoArmed = true
                    data.iaidoHoldRenderFrames = 0
                end

                if data.iaidoArmed and isDown and player:AreControlsEnabled() then
                    if data.iaidoLockout > 0.001 then
                        data.iaidoArmed = false
                        data.iaidoAiming = false
                    else
                        data.iaidoHoldRenderFrames = data.iaidoHoldRenderFrames + 1
                        if data.iaidoHoldRenderFrames >= holdThresholdFrames and not data.iaidoAiming then
                            data.iaidoAiming = true
                            data.iaidoPreviewSizeMult = ComputeSlashSizeMult(player, nil)
                            if chronos.energy > 0.001 and not chronos.active then
                                SetChronosActive(true)
                            end
                        end
                    end
                elseif data.iaidoAiming and (leftJustReleased or (not isDown) or (not player:AreControlsEnabled())) then
                    local targetPos, aimDir, isCancel = ComputeIaidoTarget(player)
                    data.iaidoAiming = false
                    data.iaidoArmed = false
                    if (not isCancel) and player:AreControlsEnabled() and data.iaidoLockout <= 0.001 then
                        data.iaidoPendingDash = { targetPos = targetPos, dir = aimDir }
                    elseif chronos.active and not IsChronosHoldKeyDown(player) then
                        SetChronosActive(false)
                    end
                elseif not isDown then
                    data.iaidoArmed = false
                    data.iaidoHoldRenderFrames = 0
                end
            end
        end
    end

    if not isPaused then
        chronos.renderClock = chronos.renderClock + 1
        if chronos.levelUpToastFrames > 0 then
            chronos.levelUpToastFrames = chronos.levelUpToastFrames - 1
        end
        if throwableState.gainFlashFrames > 0 then
            throwableState.gainFlashFrames = throwableState.gainFlashFrames - 1
        end
    end

    local anySlashing = false
    local renderStep = GetCurrentGlobalTimeScale()

    local p0 = Isaac.WorldToScreen(Vector.Zero)
    local p1 = Isaac.WorldToScreen(Vector(100, 0))
    local worldToScreenScale = math.max(0.2, (p1.X - p0.X) / 100.0)

    -- 1. 绘制角色所有活跃的程序化刀光（按柯罗诺斯时间倍率 1:1 同步慢放）
    for i = 0, game:GetNumPlayers() - 1 do
        local player = Isaac.GetPlayer(i)
        if IsZero(player) then
            local data = GetZeroData(player)
            local list = data.visualSlashes
            for idx = #list, 1, -1 do
                local slashInfo = list[idx]
                anySlashing = true
                RenderProceduralSlashArc(player, slashInfo, worldToScreenScale)
                if not isPaused then
                    slashInfo.renderAge = slashInfo.renderAge + renderStep
                    if slashInfo.renderAge >= slashInfo.totalRenderFrames then
                        table.remove(list, idx)
                    end
                end
            end
        end
    end

    -- 2. 绘制居合斩瞄准预览线、直线居合光痕与脚下红色缩短收刀条
    local anyIaidoLockedOut = RenderIaidoVisualsAndBar(isPaused, renderStep)

    -- 3. 绘制飞行中的右键投掷物与左上角钥匙同行计数 HUD
    RenderThrowablesAndHUD()

    -- 4. 绘制柯罗诺斯右下角 HUD（UI 始终 100% 原亮度不压暗）
    RenderChronosOverlayAndHUD()

    -- 5. 绘制局内准星（2 秒收刀锁定期间准星变暗灰提示无法挥刀）
    if CONFIG.VISUAL.SHOW_CURSOR and game:GetHUD():IsVisible() then
        local mouseScreenPos = Isaac.WorldToScreen(Input.GetMousePosition(true))
        local scale = anySlashing and CONFIG.VISUAL.CURSOR_SLASH_POP_SCALE or CONFIG.VISUAL.CURSOR_SCALE
        cursorSprite.Scale = Vector(scale, scale)
        if anyIaidoLockedOut then
            cursorSprite.Color = Color(0.55, 0.55, 0.60, 0.65, 0, 0, 0)
        else
            cursorSprite.Color = Color(1, 1, 1, CONFIG.VISUAL.CURSOR_ALPHA, 0, 0, 0)
        end
        cursorSprite:Render(mouseScreenPos, Vector.Zero, Vector.Zero)
    end
end
mod:AddCallback(ModCallbacks.MC_POST_RENDER, mod.OnRender)

-- 监控模块卸载事件（协助排查 Repentance+ luamod 热重载行为）
mod:AddCallback(ModCallbacks.MC_PRE_MOD_UNLOAD, function(_, unloadedMod)
    if unloadedMod == mod then
        Isaac.DebugString("[KatanaZero] MC_PRE_MOD_UNLOAD fired for current mod instance")
    end
end)

-- 加载/热重载完成诊断日志（若已在局内热重载，顺带排队刷新一次零号固有射速修正）
do
    local p0Type = -1
    local p0Name = "none"
    if game:GetNumPlayers() > 0 then
        QueueZeroDebugCache(CacheFlag.CACHE_FIREDELAY)
        local p0 = Isaac.GetPlayer(0)
        if p0 then
            p0Type = p0:GetPlayerType()
            p0Name = tostring(p0:GetName())
        end
    end
    local renderCbCount = #(Isaac.GetCallbacks(ModCallbacks.MC_POST_RENDER) or {})
    local loadMsg = string.format(
        "[KatanaZero] Loaded OK | ZERO_TYPE=%d | P0=%d(%s) | TEARS_MULT=%.2f | MIN_SIZE=%.2f | RenderCBs=%d",
        ZERO_TYPE, p0Type, p0Name, CONFIG.SLASH.INNATE_TEARS_MULT, CONFIG.SLASH.MIN_SIZE_MULT, renderCbCount
    )
    print(loadMsg)
    Isaac.DebugString(loadMsg)
end
