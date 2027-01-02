extends Node2D
## S0 主场景装配（WP0 骨架 / WP1 输入 / WP2 framework_log / WP3 子进程管理）。只使用 project/godot 内资源，不引用旧 src/。

@onready var world: GameWorld = $World
@onready var api: EntityAPI = $EntityAPI
@onready var player: PlayerEntity = $Entities/Player
@onready var partner: PartnerEntity = $Entities/Partner
@onready var input_layer: InputMapLayer = $InputLayer
@onready var hover_outline: HoverOutline = $HoverOutline
@onready var hud: S0Hud = $HUD
@onready var wheel: CommandWheel = $Wheel/WheelControl

var tables: GameTables = null
var status_ticker: StatusTicker = null
var ai_ops: AiOpsChannel = null
var ai_ops_window: AiOpsWindow = null
var log_writer: FrameworkLogWriter = null
var proc_manager: ProcManager = null
var gateway: ModelGateway = null
## Ark-A2：模型配置窗 + Token 流水窗（右下角按钮入口；键位留口 toggle_keycode=0，待 GLM 定 S0 操作规范）
var model_config_ui: ModelConfigUi = null
var token_ledger_ui: TokenLedgerUi = null
## S1-A #8：Esc 菜单（开发工具子页：模型配置 / Token 流水）
var esc_menu: EscMenu = null
## T-089：搭子预设（6 核心人设 + 7 形象同一步选；s2_preset 存档分节；HUD 头像/人设名/言行状态随选切换）
##   persona_id 写状态/存档/HUD 为真接线；言行通道当前锚 = persona_anchor.txt 单锚，卡片文本未入 prompt（诚实标注待接）
var persona_state: PersonaState = null
var preset_ui: PresetUi = null
## P2：skin / 名称应用到世界内搭子（预设/HUD/世界三处一致；只改表现）
var _dir8_skin_last: String = "__unset__"
var _dir8_name_last: String = "__unset__"
## C 全局调校面板：仅调试模式创建（默认隐藏，F9 开关；覆写只写内存/user://，不改 config）
var tuning_panel: TuningPanel = null
var macro_runner: MacroRunner = null
var fallback_pool: FallbackPool = null
var event_v0: EventV0 = null

# WP8：D13 上下文窗 + 四层通道/双槽/防 NPC 化活性系统（s1_aliveness.json）
var dialogue_ctx: DialogueContext = null
var aliveness: Aliveness = null
# WP9 批 1：S0-04 B 界面（背包 / 制作）
var bag_ui: BagUI = null
# WP9 批 2：S0-05 合成 / S0-07 腐犬 AI / S0-03 死亡结算 + F-13 重开一局
var crafting: CraftingModel = null
var threat_ai: ThreatAI = null
## S1-B #1/#2：世界活性驱动器（资源再生黎明复活 + 刷怪补充器；读 s1_world / s1_raid / s1_world_runtime）
var world_life: WorldLife = null
## B0 存档地基（A-090-ENG §二 B0）：分节持久化管理器（标记/设置等属主节随各批注册）；节流写盘+退出终写
var save_manager: SaveManager = null
var death_manager: DeathManager = null
var death_panel: DeathPanel = null
## WP9 批 3：S0-01 光与夜（F-06 夜色/严寒晕影/火把营火暖光 + 天黑前 60 s 音效）
var night_overlay: NightOverlay = null
## MAP1b：地图双档相机（仅 map_v1 档启用：跟随玩家、zoom 定死 1.0、位置 clamp 到 world_rect；fixture_wp9 无相机 → 世界=屏幕）
var map_camera: Camera2D = null
## T-093 E1：2:1 等距渲染壳（仅 map2_v1 + s2_tiles.json projection=iso_2_1 时由 _setup_iso_render 建立；逻辑/物理不动）
const IsoView = preload("res://systems/iso_view.gd")
const IsoRenderScript = preload("res://systems/iso_render.gd")
var iso_render: Node2D = null
## D13a：最小聊天输入窗（Enter 开底部输入条 / 再 Enter 发送 / Esc 取消 / 50 字截断 / 只走气泡；提交走 aliveness.say_player → L3 chat）
var chat_ui: ChatInputUi = null
## S1-D 玩法主链（LAW-1202 / LAW-1211 §4）：建筑/网格/耐久/修补/引导 + 夜袭调度 + 守夜 + 事件总线 v1 + mood 防乱切
## 新 class_name 未进 headless `--script` 全局类缓存 → 统一 preload 脚本实例化（不写类型化引用）
const S1BaseScript = preload("res://systems/s1_base.gd")
const RaidSchedulerScript = preload("res://systems/raid_scheduler.gd")
const WatchDutyScript = preload("res://systems/watch_duty.gd")
const EventBusV1Script = preload("res://systems/event_bus_v1.gd")
const MoodFxScript = preload("res://systems/mood_fx.gd")
const SfxPlayerScript = preload("res://systems/sfx_player.gd")
var s1_base = null
var raid = null
var watch = null
var bus_v1 = null
var mood_fx = null
## S1-D 收口：音效占位（AudioStreamPlayer stream=null，只记日志/计数，不出声；边界见 sfx_player.gd 头注）
var sfx = null
## S1-D 收口：M_REPAIR 代修任务（搭子 move_to(building) → interact(material)×1 → hp 回满）
const REPAIR_JOB_PX := 48.0   # 1.5 m 到位
var _repair_job: Dictionary = {}
var _mood_art_last: String = ""
var s1d_enabled: bool = false
var _raid_prev_state: String = "idle"
var _s1d_last_leave: String = ""

func _ready() -> void:
	InputMapLayer.ensure_actions()
	GameTables.boot_map_profile()
	world.build(api)
	api.register(player)
	api.register(partner)
	partner.follow_target = player
	if GameTables.map_profile_name() == GameTables.MAP_PROFILE_V1 or GameTables.map_profile_name() == GameTables.MAP_PROFILE_MAP2:
		# map_v1 / map2_v1 正式档：锚点以各自地图表为唯一真源（map_v1 玩家 1112,576 / 搭子 1076,596 / 营地 1112,660）
		player.pos = world.spawn_player
		partner.pos = world.spawn_partner
		_setup_iso_render()
		_setup_map_camera()
	hud.bind(player, partner, world.bag)
	# WP2：framework_log 写入器（project/logs/framework_log/YYYY-MM-DD.jsonl）
	log_writer = FrameworkLogWriter.new()
	log_writer.name = "LogWriter"
	add_child(log_writer)
	input_layer.setup(api, world, player, partner, wheel, hud, hover_outline)
	input_layer.telemetry = log_writer
	# T-086 滚轮缩放：主相机注入输入层（fixture 无相机 → null，滚轮缩放静默跳过）
	input_layer.map_camera = map_camera
	hover_outline.partner_ref = partner
	log_writer.write_row("proc", "system", "", "rule", 0, 0, 0, "ok")
	# B0 存档地基：启动读档（失败/版本不符→回退默认值不崩，warns 留档）；分节由属主系统注册
	save_manager = SaveManager.new()
	# T-089：搭子预设分节（s2_preset）注册须先于读档（B0 口径：读档只认已注册节），读档后取回存档覆写（id 失效回退默认）
	persona_state = PersonaState.new()
	persona_state.configure(save_manager, GameTables.get_shared())
	save_manager.load_from_disk()
	persona_state.restore_from_save()
	_apply_actor_identity()
	# WP3：子进程管理（D4）—— 模型 sha256 校验 → 拉起 llama-server（隐藏控制台 + cwd=runtime/）→ 握手 → 5 s 心跳
	proc_manager = ProcManager.new()
	proc_manager.name = "ProcManager"
	add_child(proc_manager)
	proc_manager.configure()
	proc_manager.log_writer = log_writer
	var script_mode := OS.get_cmdline_args().has("--script")
	var force_llm := OS.get_cmdline_user_args().has("--with-llm")
	# WP4：D5 异步推理通路 + D6 四步校验网关（InferenceClient 独立线程 HTTP → SchemaGate → 待执行队列 pending）
	gateway = ModelGateway.new()
	gateway.name = "ModelGateway"
	add_child(gateway)
	if not gateway.configure(proc_manager, log_writer, api, partner, world):
		push_error("ModelGateway: 校验表加载失败：%s" % str(gateway.gate.load_errors))
	# Ark-A1：按当前 provider 决定是否拉起本地 llama-server（ark 档不启，省 CPU；切回 local 时由网关按需 start_async；local 档零差异）
	gateway.auto_start_proc = (not script_mode) or force_llm
	if gateway.should_start_proc(script_mode, force_llm):
		proc_manager.start_async()
	# Ark-A2：模型配置窗（provider / Base URL / API Key 掩码 / 模型 / 测试连接 / 保存 / 恢复默认）+ Token 流水窗（明细 + 会话/本日汇总）
	model_config_ui = get_node_or_null("ModelConfigUi") as ModelConfigUi
	if model_config_ui == null:
		model_config_ui = ModelConfigUi.new()
		model_config_ui.name = "ModelConfigUi"
		add_child(model_config_ui)
	model_config_ui.configure(gateway)
	token_ledger_ui = get_node_or_null("TokenLedgerUi") as TokenLedgerUi
	if token_ledger_ui == null:
		token_ledger_ui = TokenLedgerUi.new()
		token_ledger_ui.name = "TokenLedgerUi"
		add_child(token_ledger_ui)
	token_ledger_ui.configure(gateway)
	# S1-A #8：三层 UI —— Esc 菜单（主菜单/设置/开发工具子页；模型配置·Token 流水入口收进「开发工具」，HUD 不常驻）
	esc_menu = get_node_or_null("EscMenu") as EscMenu
	if esc_menu == null:
		esc_menu = EscMenu.new()
		esc_menu.name = "EscMenu"
		add_child(esc_menu)
	esc_menu.configure(hud, model_config_ui, token_ledger_ui)
	input_layer.esc_menu = esc_menu
	# T-089：搭子预设界面（Esc 设置页「搭子预设」可再换更好）；交互启动自动打开一步选 6+7，确认进图
	preset_ui = get_node_or_null("PresetUi") as PresetUi
	if preset_ui == null:
		preset_ui = PresetUi.new()
		preset_ui.name = "PresetUi"
		add_child(preset_ui)
	preset_ui.configure(persona_state, hud)
	esc_menu.preset_ui = preset_ui
	input_layer.preset_ui = preset_ui
	if not script_mode:
		persona_state.apply_to_hud(hud)
		preset_ui.open("startup")
	# C 全局调校面板（host 2026-12-27）：仅调试模式创建（OS.is_debug_build() 或 --tuning），F9 开关，默认隐藏
	var tuning_enabled := OS.is_debug_build()
	for a_tune in OS.get_cmdline_user_args():
		if String(a_tune) == "--tuning":
			tuning_enabled = true
	if tuning_enabled:
		tuning_panel = get_node_or_null("TuningPanel") as TuningPanel
		if tuning_panel == null:
			tuning_panel = TuningPanel.new()
			tuning_panel.name = "TuningPanel"
			add_child(tuning_panel)
	# WP5：D7 宏执行器（macros.json atoms → 六宏原子序列 + 六条失败补偿 + 队首覆写 / 5 s 熔断 / 同宏连续 3 次无进展）
	macro_runner = get_node_or_null("MacroRunner") as MacroRunner
	if macro_runner == null:
		macro_runner = MacroRunner.new()
		macro_runner.name = "MacroRunner"
		add_child(macro_runner)
	if not macro_runner.configure(gateway, partner, player, api, world, log_writer):
		push_error("MacroRunner: 配置解析失败：%s" % str(macro_runner.parse_errors))
	# WP6：D9 兜底三件套（短句池 pool_sentences.json / 写死宏只允许六宏 / 沉默动作 歪头·叹气·继续干活）——
	#      接 gateway.fallback_pool（模型超时·断网·拒包 → evt=fallback src=pool）+ gateway.request_submitted（玩家发指令 L0 立回）
	fallback_pool = get_node_or_null("FallbackPool") as FallbackPool
	if fallback_pool == null:
		fallback_pool = FallbackPool.new()
		fallback_pool.name = "FallbackPool"
		add_child(fallback_pool)
	if not fallback_pool.configure(gateway, partner, player, world, log_writer):
		push_error("FallbackPool: 兜底池配置校验失败：%s" % str(fallback_pool.parse_errors))
	gateway.fallback_pool = fallback_pool
	# WP6：D11 危机事件 v0（hurt / hp_low / threat_touch / nightfall，0 Token L0 反射，不过网关）+ D10 肌肉层抢占
	#      + L0 输入回应（接 input_layer.command_executed：玩家任一有效输入 → 搭子转向输入焦点）
	event_v0 = get_node_or_null("EventV0") as EventV0
	if event_v0 == null:
		event_v0 = EventV0.new()
		event_v0.name = "EventV0"
		add_child(event_v0)
	if not event_v0.configure(gateway, macro_runner, fallback_pool, partner, player, api, world, log_writer):
		push_error("EventV0: 配置解析失败：%s" % str(event_v0.parse_errors))
	if not input_layer.command_executed.is_connected(event_v0.note_input):
		input_layer.command_executed.connect(event_v0.note_input)
	# WP9 批 3 · F-10：nightfall「点燃火源」判据（选中即持握火把）；F-08：HUD 天数/表盘读 EventV0
	event_v0.input_layer = input_layer
	hud.bind_events(event_v0)
	# WP6.5：只读数值表（s0_status/s0_partner/s0_threat/s0_items 只读不改）+ 状态 tick（玩家/搭子同一函数同一 init）
	#        + D14 ai_ops 通道（op_execute / macro_execute / plan_best / ops_log 环形 256）+ AI 操作窗口（F8 + HUD 按钮）
	#        状态经济（tick + 体力消耗阻挡）真实运行默认开；`--script` 回归脚本默认关（保 wp1/wp5/wp6 既有精确断言确定性），
	#        `--with-status-tick` 或脚本里显式置 status_ticker.enabled / tables.enforce_stamina_costs = true 可打开（wp6.5 测试即如此）。
	tables = GameTables.reload_shared()
	# T-089：预设状态回填新表实例（persona/skin 校验与展示名读同一份）
	persona_state.refresh_tables(tables)
	# S1 收口欠账：窗口标题读 s1_visual.json::hud.window_title（不改 project.godot config/name，user:// 目录不变）
	get_window().title = tables.visual_str(["hud", "window_title"], "烬土 Ashland")
	var script_mode2 := OS.get_cmdline_args().has("--script")
	var force_status := OS.get_cmdline_user_args().has("--with-status-tick")
	macro_runner.tables = tables
	status_ticker = get_node_or_null("StatusTicker") as StatusTicker
	if status_ticker == null:
		status_ticker = StatusTicker.new()
		status_ticker.name = "StatusTicker"
		add_child(status_ticker)
	status_ticker.configure(tables, player, partner, event_v0)
	status_ticker.enabled = (not script_mode2) or force_status
	tables.enforce_stamina_costs = status_ticker.enabled
	# WP9 批 2 · F-04：ctx.torch_held（选中即持握）/ ctx.near_campfire（3 m 内）由输入层与世界层提供
	status_ticker.world = world
	status_ticker.input_layer = input_layer
	ai_ops = get_node_or_null("AiOps") as AiOpsChannel
	if ai_ops == null:
		ai_ops = AiOpsChannel.new()
		ai_ops.name = "AiOps"
		add_child(ai_ops)
	if not ai_ops.configure(gateway, macro_runner, partner, player, api, world, log_writer, tables):
		push_error("AiOpsChannel: 配置校验失败：%s" % str(ai_ops.parse_errors))
	# WP9.5：吹哨决策表序 ① 危机判定需读 threat_touch 危机窗口（EventV0.is_threat_touch_window）
	ai_ops.event_v0 = event_v0
	ai_ops_window = get_node_or_null("AiOpsWindow") as AiOpsWindow
	if ai_ops_window == null:
		ai_ops_window = AiOpsWindow.new()
		ai_ops_window.name = "AiOpsWindow"
		add_child(ai_ops_window)
	ai_ops_window.configure(ai_ops, macro_runner, partner, player, api, tables)
	# WP7：Q 轮盘 / F 指向 / G 吹哨 三通路统一走 ai_ops 直连宏（src=rule；EventV0 的反射抢占仍可打断）
	input_layer.ai_ops = ai_ops
	# WP9 批 1 · S0-04 B 界面（背包 / 制作）：B 开/关；界面内左键=使用/选中；右键/Esc=关闭；[整理] → world.bag_model.sort()
	bag_ui = get_node_or_null("BagUI") as BagUI
	if bag_ui == null:
		bag_ui = BagUI.new()
		bag_ui.name = "BagUI"
		add_child(bag_ui)
	# WP9 批 2 · S0-05 合成（s0_recipes.json 只读）：CraftingModel → BagUI 制作区（能做的置顶）→ 点击 craft_requested → input_layer._on_craft_pressed
	crafting = get_node_or_null("Crafting") as CraftingModel
	if crafting == null:
		crafting = CraftingModel.new()
		crafting.name = "Crafting"
		add_child(crafting)
	crafting.configure(world, tables)
	bag_ui.configure(world.bag_model, crafting)
	input_layer.bag_ui = bag_ui
	input_layer.crafting = crafting
	if not bag_ui.slot_clicked.is_connected(input_layer._on_bag_slot_clicked):
		bag_ui.slot_clicked.connect(input_layer._on_bag_slot_clicked)
	if not bag_ui.sort_requested.is_connected(input_layer._on_bag_sort):
		bag_ui.sort_requested.connect(input_layer._on_bag_sort)
	if not bag_ui.craft_requested.is_connected(input_layer._on_craft_pressed):
		bag_ui.craft_requested.connect(input_layer._on_craft_pressed)
	# 界面开着时右键 → 统一走 InputMapLayer._on_cancel（关界面 + last_command target=bag_ui；Esc 由 _on_key 同口径处理）
	if not bag_ui.close_requested.is_connected(input_layer._on_cancel):
		bag_ui.close_requested.connect(input_layer._on_cancel)
	# WP9 批 2 · S0-07 腐犬 AI（s0_threat.json::threat 全字段只读）：与 StatusTicker 同开关口径（真实运行默认开；--script 默认关，测试显式 threat_ai.enabled=true / --with-status-tick 开）
	threat_ai = get_node_or_null("ThreatAI") as ThreatAI
	if threat_ai == null:
		threat_ai = ThreatAI.new()
		threat_ai.name = "ThreatAI"
		add_child(threat_ai)
	threat_ai.configure(tables, world, api, player, partner, event_v0)
	threat_ai.enabled = (not script_mode2) or force_status
	# S1-B #1/#2：世界活性驱动器（日时钟 → 资源再生黎明复活 + 刷怪补充器节拍）；开关同 ThreatAI（--script 默认关）
	world_life = get_node_or_null("WorldLife") as WorldLife
	if world_life == null:
		world_life = WorldLife.new()
		world_life.name = "WorldLife"
		add_child(world_life)
	world_life.configure(tables, world, api, player, partner, event_v0, threat_ai)
	# 调校面板日长/白天默认值读取器（面板懒构建，首次 F9 打开时已就绪）
	if tuning_panel != null:
		tuning_panel.day_len_provider = Callable(world_life, "_day_len")
		tuning_panel.daylight_provider = Callable(world_life, "_daylight_s")
	world_life.set_enabled((not script_mode2) or force_status)
	# S1-B #3：搭子自主微行为（表现层，不碰资源）；开关同 StatusTicker（--script 默认关，真实运行默认开）
	partner.micro = PartnerMicro.new()
	partner.micro.configure(partner, tables, event_v0, world, threat_ai)
	partner.micro_enabled = (not script_mode2) or force_status
	# ---------------- S1-D 玩法主链（LAW-1202 / LAW-1211 §4） ----------------
	# 开关口径同 StatusTicker / ThreatAI / WorldLife：真实运行默认开；`--script` 回归默认关（`--with-status-tick` 强制开）
	# 1) 建筑子系统：网格吸附 / 占地 / 放置门禁 / 拆返 70% / 耐久 / 损毁不清零 / 修补 / 建家引导 / 四类遮挡 / 储物箱 / 床 / 净化装置 / 拒马反伤
	s1_base = S1BaseScript.new()
	s1_base.name = "S1Base"
	add_child(s1_base)
	s1_base.configure(tables, world, api, player, partner)
	# 2) 事件总线 v1（7 类事件优先级/冷却/占麦）+ 3) mood 防乱切（6 枚举 ↔ 6 图，1:1；只输出 sfx 字段不播）
	bus_v1 = EventBusV1Script.new()
	bus_v1.configure(tables)
	mood_fx = MoodFxScript.new()
	mood_fx.configure(tables)
	# 3b) 音效占位（最小 sfx 表：s1_mood.json moods[*].sfx + raid_warn；stream=null 空实现）
	sfx = SfxPlayerScript.new()
	sfx.name = "Sfx"
	add_child(sfx)
	sfx.configure(tables)
	# 4) 夜袭调度（日程 / 90s 预警 / 18m 外缘生成 / 索敌 玩家>建筑 / 挡路 1.5s / 反伤 / 掉落）+ 5) 守夜
	raid = RaidSchedulerScript.new()
	raid.name = "RaidScheduler"
	add_child(raid)
	raid.configure(tables, world, api, player, partner, s1_base, bus_v1)
	watch = WatchDutyScript.new()
	watch.configure(tables, partner, player, api, raid, s1_base)
	s1d_enabled = (not script_mode2) or force_status
	s1_base.enabled = s1d_enabled
	raid.enabled = s1d_enabled
	watch.enabled = s1d_enabled
	world_life.raid = raid
	crafting.s1_enabled = s1d_enabled
	if s1d_enabled:
		crafting.reload()
	input_layer.s1_base = s1_base
	input_layer.watch = watch
	input_layer.raid = raid
	input_layer.bus_v1 = bus_v1
	input_layer.mood_fx = mood_fx
	input_layer.event_v0 = event_v0   # S1-D 收口：E 交互判昼夜（床白天小憩）
	hud.s1_base = s1_base
	hud.raid = raid
	hud.crafting = crafting
	# S1 收口 C2：受损清单行内「代修」按钮 → main 的 M_REPAIR 执行器；代修进度回喂 HUD
	if hud.has_signal("partner_repair_requested") and not hud.partner_repair_requested.is_connected(order_partner_repair):
		hud.partner_repair_requested.connect(order_partner_repair)
	# WP9 批 2 · S0-03 死亡结算（三行面板 / 软核复活 / 墓碑）+ F-13 重开一局
	death_panel = get_node_or_null("DeathPanel") as DeathPanel
	if death_panel == null:
		death_panel = DeathPanel.new()
		death_panel.name = "DeathPanel"
		add_child(death_panel)
	death_manager = get_node_or_null("DeathManager") as DeathManager
	if death_manager == null:
		death_manager = DeathManager.new()
		death_manager.name = "DeathManager"
		add_child(death_manager)
	death_manager.tables = tables
	death_manager.world = world
	death_manager.api = api
	death_manager.player = player
	death_manager.partner = partner
	death_manager.ev0 = event_v0
	death_manager.threat_ai = threat_ai
	death_manager.input_layer = input_layer
	death_manager.crafting = crafting
	death_manager.ticker = status_ticker
	death_manager.macro_runner = macro_runner
	death_manager.hud = hud
	death_manager.panel = death_panel
	death_manager.configure()
	death_manager.enabled = (not script_mode2) or force_status
	input_layer.death = death_manager
	if not death_panel.restart_requested.is_connected(_on_restart_requested):
		death_panel.restart_requested.connect(_on_restart_requested)
	# WP8：D13 上下文窗（最近 ≤4 轮 ≤100 token）+ 活性系统（L1 事件真话 / L2 主动心跳 / L3 搭话 / 双槽 / 防偷懒后检 / 兜底分账）
	#      非 --script 模式默认开；`--script` 回归默认关（保 wp0–wp7 断言确定性），`--with-aliveness` 可强制开（soak 用）
	dialogue_ctx = DialogueContext.new()
	if not dialogue_ctx.configure(ProcManager.default_project_dir()):
		push_error("DialogueContext: 配置解析失败：%s" % str(dialogue_ctx.parse_errors))
	aliveness = get_node_or_null("Aliveness") as Aliveness
	if aliveness == null:
		aliveness = Aliveness.new()
		aliveness.name = "Aliveness"
		add_child(aliveness)
	if not aliveness.configure(gateway, dialogue_ctx, partner, player, fallback_pool, event_v0, log_writer, ProcManager.default_project_dir()):
		push_error("Aliveness: 配置校验失败：%s" % str(aliveness.parse_errors))
	gateway.aliveness = aliveness
	gateway.dialogue_ctx = dialogue_ctx
	if not event_v0.event_fired.is_connected(aliveness.on_event):
		event_v0.event_fired.connect(aliveness.on_event)
	if not ai_ops.op_done.is_connected(aliveness.on_op_done):
		ai_ops.op_done.connect(aliveness.on_op_done)
	var script_mode3 := OS.get_cmdline_args().has("--script")
	var force_aliveness := OS.get_cmdline_user_args().has("--with-aliveness")
	aliveness.set_enabled((not script_mode3) or force_aliveness)
	# D13a：最小聊天输入窗（GLM A-068-GLM）——Enter 开/发（已定键位 LAW-1401 §1）、Esc 取消、空消息不发、50 字截断提示「最多 50 字」；
	#      输入态游戏键由 input_layer 挂起（世界不暂停）；提交唯一入口 aliveness.say_player → L3 chat（provider local/ark 同一通道）；死亡态拒开
	chat_ui = get_node_or_null("ChatInputUi") as ChatInputUi
	if chat_ui == null:
		chat_ui = ChatInputUi.new()
		chat_ui.name = "ChatInputUi"
		add_child(chat_ui)
	chat_ui.configure(aliveness, partner, player, event_v0, death_manager)
	chat_ui.toggle_keycode = KEY_ENTER
	input_layer.chat_ui = chat_ui
	# WP9 批 3 · S0-01 / F-06：夜色覆盖层（夜段压暗 + <34℃ 视野边缘压暗 + 火把 3 m / 营火 4 m 暖光 + 天黑前 60 s 音效）
	#   独立 Node2D（z 50/51），不进 world._objects、不碰 s0_art_ground 单图；HUD 为 CanvasLayer(1) 在其上
	night_overlay = get_node_or_null("NightOverlay") as NightOverlay
	if night_overlay == null:
		night_overlay = NightOverlay.new()
		night_overlay.name = "NightOverlay"
		add_child(night_overlay)
	night_overlay.configure(player, partner, world, event_v0, input_layer)
	night_overlay.set_enabled(true)

## T-093 E1：等距渲染壳（map2_v1 + iso_2_1 才建；失败则不建，回退 World 自绘逻辑坐标——不崩，非方格 TileMap）
func _setup_iso_render() -> void:
	iso_render = null
	if GameTables.map_profile_name() != GameTables.MAP_PROFILE_MAP2:
		return
	if not IsoView.is_active():
		return
	var ir := IsoRenderScript.new()
	ir.name = "IsoRender"
	add_child(ir)
	if ir.setup(world, get_node_or_null("Entities")):
		iso_render = ir
	else:
		push_warning("[iso] IsoRender.setup 失败（s2_tiles.json/临时 iso 地表缺失？）→ 不启用等距壳")
		remove_child(ir)
		ir.queue_free()

## MAP1b → S1-A #3：map_v1 相机（仅正式档建；zoom 读 s0_map.json::profiles.map_v1.camera_zoom=1.2；中心跟随玩家并 clamp 到 world_rect，四边不露黑）
func _setup_map_camera() -> void:
	if map_camera == null:
		map_camera = get_node_or_null("MapCamera") as Camera2D
	if map_camera == null:
		map_camera = Camera2D.new()
		map_camera.name = "MapCamera"
		add_child(map_camera)
	var z: float = GameTables.get_shared().map_camera_zoom()
	map_camera.zoom = Vector2(z, z)
	map_camera.enabled = true
	map_camera.make_current()
	# T-086 A-109-VFX：镜头震动注册（trauma² 衰减，位移读 fx.hit.shake_max_offset_px）
	# T-086 打回④：--script 回归模式 autoload 不实例化 → FXKit 缺席时静默跳过（优雅回退）
	var fx: Node = get_node_or_null("/root/FXKit")
	if fx != null:
		fx.register_camera(map_camera)
	_update_map_camera()

func _update_map_camera() -> void:
	if map_camera == null or world == null or player == null:
		return
	var vp := get_viewport_rect().size
	var z := map_camera.zoom
	var half := Vector2(vp.x * 0.5 / maxf(z.x, 0.001), vp.y * 0.5 / maxf(z.y, 0.001))
	# T-093 E1：等距壳生效 → 相机靶心/边界都换到等距渲染坐标（逻辑 pos 经 IsoView.to_render；clamp 到地表 iso 包围盒）
	if iso_render != null and iso_render.active:
		var rt: Vector2 = IsoView.to_render(player.pos)
		var bb: Rect2 = iso_render.camera_bbox()
		var rcx := clampf(rt.x, bb.position.x + half.x, maxf(bb.position.x + half.x, bb.end.x - half.x))
		var rcy := clampf(rt.y, bb.position.y + half.y, maxf(bb.position.y + half.y, bb.end.y - half.y))
		map_camera.global_position = Vector2(rcx, rcy)
		return
	var wr: Rect2 = world.map_rect
	var cx := clampf(player.pos.x, wr.position.x + half.x, maxf(wr.position.x + half.x, wr.end.x - half.x))
	var cy := clampf(player.pos.y, wr.position.y + half.y, maxf(wr.position.y + half.y, wr.end.y - half.y))
	map_camera.global_position = Vector2(cx, cy)

func _process(delta: float) -> void:
	if save_manager != null:
		save_manager.tick_autosave(Time.get_ticks_msec())
	_apply_actor_identity()
	_update_map_camera()
	_s1d_tick(delta)

## P2：预设/存档 skin_id → 世界内搭子 8 向 profile + 名称（只表现层；每帧仅在值变化时应用）
func _apply_actor_identity() -> void:
	if persona_state == null or partner == null or not is_instance_valid(partner):
		return
	if persona_state.skin_id != _dir8_skin_last:
		_dir8_skin_last = persona_state.skin_id
		if _dir8_skin_last != "":
			partner.set_skin_id(_dir8_skin_last)
	var dn: String = persona_state.display_name()
	if dn != _dir8_name_last:
		_dir8_name_last = dn
		partner.set_identity_name(dn)

## S1-D 驱动器：时钟（EventV0.time_s）→ 夜袭调度 / 守夜 / 建筑计时（修补·搬仓·小憩）/ 事件总线 v1 / mood 防乱切 / 合成前置站。
## 不依赖 enabled 的部分：crafting 前置站同步 + 半血事件消费（测试可直接调 s1_base.damage 后看总线）。
func _s1d_tick(delta: float) -> void:
	if s1_base == null or raid == null:
		return
	var now_ms := Time.get_ticks_msec()
	var dl := 480.0
	var daylight := 300.0
	var t_s := 0.0
	if event_v0 != null and is_instance_valid(event_v0):
		dl = maxf(1.0, float(event_v0._day_len()))
		daylight = float(event_v0._daylight_s())
		t_s = float(event_v0.time_s)
	var tod := fmod(maxf(0.0, t_s), dl)
	var day := int(floor(maxf(0.0, t_s) / dl)) + 1
	bus_v1.set_day(day)
	# 合成前置站（S1-03「需工作台 / 需营火」）：按现存未毁建筑同步
	crafting.set_stations(int(s1_base.count_kind("workbench", true)) > 0, int(s1_base.count_kind("campfire", true)) > 0)
	if s1d_enabled:
		raid.tick(delta, day, tod, daylight)
		s1_base.repair_tick(delta)
		s1_base.haul_tick(delta)
		s1_base.nap_tick(delta, tod < daylight, raid.is_active())
		watch.tick(delta)
		# 四类遮挡：被遮主体（搭子/玩家）alpha→0.35，保留脚下描边环（wall/canopy/roof/cliff 读 s1_buildings.json::occlusion）
		var occs: Array = s1_base.building_occluders()
		if partner != null and is_instance_valid(partner) and partner.has_method("apply_occlusion"):
			partner.apply_occlusion(s1_base.occlusion_alpha(partner.pos, occs))
		if player != null and is_instance_valid(player) and player.has_method("apply_occlusion"):
			player.apply_occlusion(s1_base.occlusion_alpha(player.pos, occs))
		# M_REPAIR 代修（搭子到位 → 扣料 ×1 → hp 回满）；进度回喂 HUD 受损清单
		_repair_job_tick()
		if hud != null and hud.has_method("set_partner_repair_state"):
			hud.set_partner_repair_state(get_repair_job_state())
	# 夜袭预警：状态 idle→warn → 事件总线 raid_incoming（每夜 1 次，p2）+ 搭子播报
	if raid.state == "warn" and _raid_prev_state != "warn":
		var wi: Dictionary = raid.warn_info()
		bus_v1.trigger("raid_incoming", now_ms, {"text": String(wi.get("text", ""))})
		_announce(String(wi.get("partner_line", "")), "raid_incoming")
		_play_sfx(String(wi.get("sfx", "raid_warn")), "raid_warn")
	# 守夜离岗（体力不够）→ 原因气泡 + 回营
	if watch != null and watch.enabled:
		var ws: Dictionary = watch.get_state()
		if String(watch.leave_reason) != "" and String(watch.leave_reason) != _s1d_last_leave:
			_s1d_last_leave = String(watch.leave_reason)
			_announce(_s1d_last_leave, "watch_leave")
		elif bool(ws.get("watching", false)):
			_s1d_last_leave = ""
	# 建筑半血（hp<50%，每件 1 次；冷却 60 s 在总线内）→ base_damaged + 搭子播报 1 次
	for bid in s1_base.consume_half_events():
		var r: Dictionary = bus_v1.trigger("base_damaged", now_ms, {"id": String(bid)})
		if bool(r.get("accepted", false)):
			_announce(String(r.get("text", "")), "base_damaged")
			var mr: Dictionary = mood_fx.request_mood("sad", now_ms)
			if bool(mr.get("accepted", false)):
				_play_sfx(String(mr.get("sfx", "")), "mood_sad")
	# mood → 搭子表情贴图（6 图 1:1；MoodFx 管 ≥2s 冷却/抢占，这里只在 art 变化时同步 Sprite2D）
	if partner != null and is_instance_valid(partner) and partner.has_method("set_mood_art") and mood_fx != null:
		var art_now: String = String(mood_fx.current_art)
		if art_now != _mood_art_last:
			_mood_art_last = art_now
			partner.set_mood_art(art_now)
	_raid_prev_state = String(raid.state)

## S1-D 收口：音效占位播放（无 stream → played=false, reason=placeholder_no_stream；只记计数）
func _play_sfx(sfx_name: String, source: String = "") -> Dictionary:
	if sfx == null or sfx_name == "":
		return {"ok": false, "played": false, "reason": "no_sfx"}
	return sfx.play(sfx_name, source)

## S1-D 收口 · S1-07：下 M_REPAIR 代修令 —— 搭子 move_to(building) → interact(material)×1 → hp 回满
## 返回 {ok, reason, id, macro}
func order_partner_repair(id: String) -> Dictionary:
	if s1_base == null or partner == null or not is_instance_valid(partner):
		return {"ok": false, "reason": "not_ready", "id": id, "macro": ""}
	if not s1_base.buildings.has(id):
		return {"ok": false, "reason": "unknown", "id": id, "macro": ""}
	var rec: Dictionary = s1_base.buildings[id]
	if float(rec.get("hp", 0.0)) >= float(rec.get("hp_max", 1.0)) and not bool(rec.get("destroyed", false)):
		return {"ok": false, "reason": "full_hp", "id": id, "macro": ""}
	var need: Dictionary = s1_base.repair_materials(String(rec.get("kind", "")))
	var missing: Dictionary = s1_base._have(need)
	if not missing.is_empty():
		return {"ok": false, "reason": "need_material", "id": id, "macro": "", "missing": missing}
	var bpos: Vector2 = rec.get("pos", Vector2.ZERO)
	_repair_job = {"id": id, "pos": bpos, "started_ms": Time.get_ticks_msec(), "done": false, "last_reason": ""}
	partner.set_macro("M_REPAIR", bpos, true, REPAIR_JOB_PX)
	_announce("我去修！", "m_repair")
	return {"ok": true, "reason": "ok", "id": id, "macro": "M_REPAIR"}

func get_repair_job_state() -> Dictionary:
	if _repair_job.is_empty():
		return {"active": false, "id": "", "pos": Vector2.ZERO, "macro": ""}
	return {"active": true, "id": String(_repair_job.get("id", "")), "pos": _repair_job.get("pos", Vector2.ZERO), "macro": (String(partner.get_macro()) if partner != null and is_instance_valid(partner) and partner.has_method("get_macro") else "")}

func _repair_job_tick() -> void:
	if _repair_job.is_empty():
		return
	if s1_base == null or partner == null or not is_instance_valid(partner):
		_repair_job.clear()
		return
	var id: String = String(_repair_job.get("id", ""))
	# 宏被外部改掉（Q 轮盘/事件抢占/指向命令）→ 取消代修，让位
	if partner.has_method("get_macro") and String(partner.get_macro()) != "M_REPAIR":
		_repair_job.clear()
		return
	if not s1_base.buildings.has(id):
		_repair_job.clear()
		partner.set_macro("M_FOLLOW")
		return
	var rec: Dictionary = s1_base.buildings[id]
	var bpos: Vector2 = rec.get("pos", _repair_job.get("pos", Vector2.ZERO))
	_repair_job["pos"] = bpos
	if partner.pos.distance_to(bpos) > REPAIR_JOB_PX + 4.0:
		return
	# 到位：interact(material)×1 → hp 回满
	var r: Dictionary = s1_base.repair_by_partner(id)
	_repair_job.clear()
	partner.set_macro("M_FOLLOW")
	if bool(r.get("ok", false)):
		partner.set_action("interact", id, {"repair": true, "by": "partner"})
		_announce("修好了！", "m_repair")
		_play_sfx("cheer", "m_repair")
	else:
		_announce("修不了（%s）" % String(r.get("reason", "")), "m_repair")

func _announce(text: String, source: String) -> void:
	if partner == null or not is_instance_valid(partner) or text == "":
		return
	var ms := int(GameTables.get_shared().s1b_num("bus", "announce_ms", 3000.0))
	partner.set_bubble(text, ms, "s1d_" + source)

## 相机换算唯一 helper（屏幕 ⇄ 世界；fixture 无相机 → 恒等）。input_map._update_cursor 是唯一调用入口。
func world_to_screen(p: Vector2) -> Vector2:
	return api.world_to_screen(p) if api != null else p

func screen_to_world(p: Vector2) -> Vector2:
	return api.screen_to_world(p) if api != null else p

## F-13 死亡面板 [重开一局] 按钮 → 全新档（实体 22 / t=0 day1 / bag 孢果×2）
func _on_restart_requested() -> void:
	if death_manager != null:
		death_manager.restart_new_game("restart_btn")
		if hud != null:
			hud.set_feedback("▶ 重开一局：全新档（第 1 天 0 秒，实体 %d，背包 孢果×2）" % (api.count() if api != null else 0))
		var tick := Engine.get_process_frames()
		input_layer.last_command = {"kind": "restart", "verb": "restart", "target": "new_game", "frame": tick, "ok": true, "text": "重开一局：全新档"}
		input_layer.command_executed.emit(input_layer.last_command)

func _exit_tree() -> void:
	# B0 存档：退出终写一次（节流口径外的保底落盘）
	if save_manager != null and save_manager.dirty:
		save_manager.save_to_disk()
	# 正常退出路径：停止子进程（优雅 → 3 s → 强杀），删 llama.pid；崩溃/强杀由监督进程与 Job Object 兜底
	if proc_manager != null:
		print("[main] _exit_tree → shutdown ProcManager (state=%s pid=%d port=%d)" % [proc_manager.state, proc_manager.llama_pid, proc_manager.port])
		if gateway != null:
			gateway.shutdown()
		proc_manager.shutdown_async()
		print("[main] _exit_tree 完成：state=%s llama.pid exists=%s" % [proc_manager.state, str(FileAccess.file_exists(proc_manager.pid_file_path))])