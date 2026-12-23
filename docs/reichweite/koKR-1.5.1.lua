-- HIVE Farm 1.5.1, Korean (koKR). Based on the translation in issue #1.
-- All 478 texts, in the order of HIVEFarm/Locale.lua. This replaces the list for 1.3.0.
--
-- TODO   new text, still in English: 120
-- CHECK  the English changed after 1.1.1, the Korean is unchanged: 126
-- Everything without a mark is done: 232
--
-- Keep %s and %d in the same number and order, and leave |cff...|r and /hf commands as they are.
-- Delete the TODO or CHECK line once a text is finished.
local KO = {
    ADDON_SUB = "FARM",
    TAB_SESSION = "세션",
    TAB_STATS = "통계",
    TAB_PRICES = "시세",
    TAB_HUD = "HUD",
    GPH_SUFFIX = "/시간",
    GPH_UNIT_SHORT = "/시",
    STATUS_ACTIVE = "진행 중",
    STATUS_LIVE_PILL = "진행 · %s",
    SRC_CHIP_AH = "경매",
    SRC_CHIP_DE = "마추",
    SRC_CHIP_VND = "상점",
    -- CHECK  now: "Rule"
    --        was: "Sale rule"
    SRC_CHIP_RULE = "판매 규칙",
    -- TODO
    SRC_CHIP_MARKET = "AH",
    -- TODO
    SRC_CHIP_CUSTOM = "Custom",
    -- TODO
    SRC_CHIP_IGNORED = "Ignored",
    SESSION_LABEL = "세션",
    RAW_GOLD = "골드",
    NET_VALUE = "순수익",
    REPAIRS = "수리비",
    CONSUMABLES = "소모품",
    RUN_LABEL = "회차",
    PB_LABEL = "최고",
    -- CHECK  now: "New best"
    --        was: "New best!"
    NEW_PB = "신기록!",
    NO_PB_YET = "첫 도전",
    LOCKOUTS_LABEL = "인던",
    LOCKOUTS_FULL = "입장 제한",
    -- CHECK  now: "free in %s"
    --        was: "Limit · free ~%s"
    LOCKOUTS_FULL_IN = "약 %s 후 해제",
    RESET_BTN = "초기화",
    -- CHECK  now: "Press Start before your first pull."
    --        was: "Press Start and loot something to begin."
    NO_LOOT_YET = "시작을 누르고 전리품을 획득하세요.",
    BTN_START = "시작",
    BTN_PAUSE = "정지",
    BTN_RESUME = "재개",
    BTN_NEW_SHORT = "신규",
    BTN_CONFIRM = "확인?",
    READY = "대기",
    PAUSED = "일시 정지",
    PAUSED_AFK = "정지 (자리 비움)",
    -- CHECK  now: "Paused (resting)"
    --        was: "Paused (City)"
    PAUSED_CITY = "정지 (도시)",
    BAGS_LOW = "여유 %d회",
    -- CHECK  now: "Start the timer and count new loot."
    --        was: "Start tracking your farm session."
    TIP_START = "앵벌 기록을 시작합니다.",
    -- TODO
    TIP_RESUME = "Continue this session with your next drop.",
    -- CHECK  now: "Stop counting time and loot until you resume."
    --        was: "Pause or resume the timer."
    TIP_PAUSE = "시간 측정을 멈추거나 다시 시작합니다.",
    -- CHECK  now: "Starts over. This session is kept under Stats."
    --        was: "Clear current session back to zero."
    TIP_NEW_SESSION = "현재 세션 기록을 지웁니다.",
    -- CHECK  now: "Click again to start over."
    --        was: "Click once more to clear this session."
    TIP_NEW_CONFIRM = "한 번 더 누르면 현재 세션 기록이 지워집니다.",
    -- CHECK  now: "Always sold to the vendor, even if auctions pay more."
    --        was: "This sale rule takes priority even if auctions or disenchanting pay more. You still sell at the vendor."
    TIP_PERM_VENDOR_ACTIVE = "경매나 마력 추출 수익이 더 높아도 이 판매 규칙을 우선합니다. 실제 판매는 상점에서 합니다.",
    -- CHECK  now: "A left-click changes the price for this session only."
    --        was: "A left-click only changes the estimate. You sell at the vendor."
    TIP_VENDOR_SCOPE = "좌클릭하면 평가액만 바뀝니다. 실제 판매는 상점에서 합니다.",
    TIP_VENDOR_FIXED = "이번 세션에 상점가 적용",
    LOOT_RULE_PRICE = "항상 상점가 적용",
    -- CHECK  now: "Or type /hf swap."
    --        was: "Click to switch to the micro bar, or use /hf swap."
    TIP_SWAP_TO_MICRO = "클릭 또는 /hf swap으로 미니 바로 전환합니다.",
    -- CHECK  now: "Or type /hf swap."
    --        was: "Click to switch to the compact tile, or use /hf swap."
    TIP_SWAP_TO_COMPACT = "클릭 또는 /hf swap으로 요약창으로 전환합니다.",
    -- CHECK  now: "Open the menu"
    --        was: "Open session & settings"
    TIP_OPEN_WINDOW = "세션 및 설정 열기",
    -- CHECK  now: "Hide the HUD. The minimap button or /hf show brings it back."
    --        was: "Hide the HUD. Click the HIVE Farm icon on the minimap or use /hf show to bring it back."
    TIP_HIDE_HUD = "HUD를 숨깁니다. 미니맵 아이콘을 클릭하거나 /hf show로 다시 표시하세요.",
    -- CHECK  now: "Resets the instances you left. The hourly count stays."
    --        was: "Reset the instances you left. This won't free an hourly slot."
    TIP_RESET_OK = "나온 인던을 초기화합니다. 시간당 입장 횟수는 복구되지 않습니다.",
    -- CHECK  now: "Wait until combat ends to reset."
    --        was: "Finish combat first before resetting."
    TIP_RESET_COMBAT = "전투가 끝난 뒤 초기화하세요.",
    -- CHECK  now: "Leave the instance before resetting."
    --        was: "Step outside the instance to reset."
    TIP_RESET_INSIDE = "인던 밖으로 나가서 초기화하세요.",
    -- CHECK  now: "Only the group leader can reset."
    --        was: "Only the group leader can reset. If they also use HIVE Farm, their reset syncs to you automatically."
    TIP_RESET_LEADER = "파티장만 초기화할 수 있습니다. 파티장도 HIVE Farm을 사용하면 초기화가 자동 동기화됩니다.",
    -- CHECK  now: "The next visit drops off in %s. A reset doesn't change that."
    --        was: "The next recorded entry expires in %s. A reset won't clear the hourly limit."
    TIP_RESET_CAPPED = "다음 입장 기록은 %s 후 만료됩니다. 초기화해도 시간당 제한은 유지됩니다.",
    TIP_RUN_FIRST = "이 인던의 첫 기록입니다.",
    -- CHECK  now: "Five runs an hour at 12:00 each"
    --        was: "5/hr pacing (target: 12:00 / run)"
    TIP_PACING_HEAD = "시간당 5회 기준 (회당 12분)",
    -- CHECK  now: "%s to 12:00. At this pace you may reach the limit."
    --        was: "%s to 12:00. At this pace you may reach the hourly cap."
    TIP_PACING_UNDER = "12분까지 %s 남았습니다. 이 속도라면 입장 제한에 걸릴 수 있습니다.",
    TIP_PACING_OK = "이 속도라면 5회에 1시간 이상 걸립니다.",
    -- CHECK  now: "Goal reached"
    --        was: "Goal reached!"
    TIP_GOAL_DONE = "목표 달성!",
    -- CHECK  now: "Loot some gold to see how long you have left."
    --        was: "ETA appears once gold starts coming in."
    TIP_GOAL_ETA_WAIT = "골드를 벌기 시작하면 예상 시간이 표시됩니다.",
    -- CHECK  now: "Change your gold goal (0 turns it off)"
    --        was: "Click to change gold goal (0 = off)."
    TIP_GOAL_CLICK = "클릭하여 목표 골드를 변경합니다. (0은 끄기)",
    -- TODO
    TIP_GOAL_SET = "Set a gold goal",
    -- TODO
    SLASH_GOAL_USAGE = "|cffffcf54/hf goal 150|r sets a goal of 150g · Use 0 to turn it off (max 100000g).",
    GOLD_GOAL_LABEL = "목표 골드",
    GOAL_OFF = "끔",
    -- CHECK  now: "Type an amount in gold and press Enter. Leave it empty for no goal."
    --        was: "Type an amount in gold and press Enter. The progress bar in your HUD fills up as you get closer. Empty = off."
    TIP_GOAL_INPUT = "골드 단위로 입력한 뒤 Enter를 누르세요. HUD에 달성률이 표시됩니다. 비워 두면 꺼집니다.",
    TIP_CLEAR_BEST = "이 최고 기록 삭제",
    -- CHECK  now: "A slot may be free"
    --        was: "Estimated count"
    NOTICE_SLOT_FREED = "예상 횟수",
    -- CHECK  now: "Gold goal reached"
    --        was: "Gold goal reached!"
    NOTICE_GOLD_GOAL = "목표 골드 달성!",
    KPI_GPH = "시간당 골드",
    KPI_NET = "순수익",
    KPI_TIME = "활동 시간",
    KPI_NET_RATE = "시간당 순수익",
    KPI_GROSS_RATE = "시간당 총수익",
    KPI_COSTS_SUB = "비용 -%s",
    KPI_GOAL_SUB = "목표 %sg · %d%%",
    SEC_LOOT = "전리품",
    LOOT_COUNT_FMT = "아이템 %d개",
    LOOT_COUNT_ONE = "아이템 1개",
    LOOT_ENTRIES = "%d건",
    LOOT_ENTRY = "1건",
    LOOT_RANGE_FMT = "%d~%d / %d",
    LOOT_MORE = "더 보기",
    LOOT_LESS = "접기",
    HUD_LOOT_EMPTY = "전리품 없음",
    -- TODO
    LOOT_MORE_N = "%d more",
    -- TODO
    LOOT_HIDDEN_N = "%d not in view",
    -- TODO
    LOOT_BY_VALUE = "by value",
    -- TODO
    LOOT_BY_LATEST = "newest first",
    -- TODO
    LOOT_SORT_TO_VALUE = "Click to put the most valuable first.",
    -- TODO
    LOOT_SORT_TO_LATEST = "Click to put the newest drops first.",
    -- TODO
    TIP_LOOT_COUNT = "%d looted",
    -- TODO
    TIP_LOOT_NOW = "last one just now",
    -- TODO
    TIP_LOOT_MINUTES = "last one %d min ago",
    -- TODO
    TIP_LOOT_HOURS = "last one %d h ago",
    -- TODO
    TIP_LOOT_TOTAL = "Total value",
    -- TODO
    TIP_LOOT_VALUE = "Value",
    -- TODO
    TIP_LOOT_EACH = "Count × price",
    -- TODO
    TIP_LOOT_PRICE = "Price from",
    -- TODO
    TIP_LOOT_STALE = "%s (old)",
    -- TODO
    TIP_LOOT_SHIFT = "Hold Shift",
    -- TODO
    TIP_LOOT_WOW = "WoW tooltip",
    -- CHECK  now: "Show more items · Mouse wheel scrolls"
    --        was: "Show more drops · Mouse wheel scrolls"
    LOOT_TIP_EXPAND = "전리품 더 보기 · 휠로 스크롤",
    -- CHECK  now: "Show fewer items · Mouse wheel scrolls"
    --        was: "Show fewer drops · Mouse wheel scrolls"
    LOOT_TIP_COLLAPSE = "전리품 접기 · 휠로 스크롤",
    SRC_CHIP_SOLD = "판매 완료",
    -- CHECK  now: "A visit counts for an hour after you leave."
    --        was: "Each visit counts until an hour after you leave or log out inside."
    VISITS_EMPTY = "퇴장하거나 인던 안에서 접속을 종료한 뒤 1시간까지 입장 횟수에 포함됩니다.",
    VISIT_ACTIVE = "내부",
    -- CHECK  now: "Wait before resetting. Your farmer would log in at their hearthstone."
    --        was: "Wait before resetting. Your farm character would be sent to their hearthstone location on login."
    MSG_ALT_RESET_RISK = "아직 초기화하지 마세요. 앵벌 캐릭터가 접속할 때 귀환석 지정 장소로 이동합니다.",
    NO_RUNS_YET = "인던을 완료하면 첫 기록이 저장됩니다.",
    BTN_NEW_SESSION = "새 세션",
    TIP_LOCKOUT_TITLE = "인던 (시간당 5회)",
    TIP_LOCKOUT_SLOT_FREE = "%s 후 만료",
    TIP_RESET_TITLE = "인던 초기화",
    TIP_SHIFT_FORCE_KEY = "Shift+클릭",
    TIP_SHIFT_FORCE_ACT = "그래도 시도",
    TIP_KEY_LCLICK = "좌클릭",
    TIP_KEY_RCLICK = "우클릭",
    TIP_KEY_SKIP_DE = "× / 우클릭",
    TIP_KEY_SHIFT = "Shift+클릭",
    TIP_KEY_DRAG = "드래그",
    TIP_ACT_SHOW_HUD = "HUD 표시 전환",
    TIP_ACT_MENU = "세션 및 설정",
    TIP_ACT_SWAP = "요약창 / 미니 바 전환",
    TIP_ACT_DRAG = "미니맵 주변으로 이동",
    TIP_ACT_DISENCHANT = "마력 추출",
    TIP_ACT_SKIP = "건너뛰기",
    TIP_ACT_OPEN = "상자 열기",
    -- CHECK  now: "Sell these stacks"
    --        was: "Sell this batch"
    TIP_ACT_SELL_BATCH = "이번 묶음 판매",
    TIP_ACT_DELETE_JUNK = "이 묶음 삭제",
    TIP_ACT_VENDOR_SESSION = "이번 세션에 상점가 적용",
    TIP_ACT_VENDOR_AUTO = "자동 가격 복원",
    -- CHECK  now: "Always offer for sale"
    --        was: "Always offer this item for sale"
    TIP_ACT_VENDOR_PERM = "항상 판매 목록에 추가",
    TIP_ACT_VENDOR_CLEAR = "판매 규칙 삭제",
    TIP_ACT_VENDOR_FUTURE = "이후 획득분을 판매 목록에 추가",
    -- TODO
    TIP_ACT_VENDOR_RULE = "Always use the vendor price",
    -- TODO
    TIP_ACT_VENDOR_RULE_CLEAR = "Remove vendor price rule",
    TIP_RULE_UNCLEAR = "종류가 불분명해 규칙 적용 불가",
    LOOTED_BY = "획득자",
    LOOT_UNKNOWN_OWNER = "알 수 없는 캐릭터",
    LOOT_CHARACTER = "캐릭터 %d",
    TIP_ACT_REMOVE_ROW = "세션에서 제외",
    -- TODO
    TIP_ACT_PRICE_MENU = "Price & options",
    -- TODO
    RULE_MODE_AUTO = "Automatic",
    -- TODO
    RULE_MODE_MARKET = "Market value (AH)",
    -- TODO
    RULE_MODE_VENDOR = "Vendor price",
    -- TODO
    RULE_MODE_SELL = "Vendor & auto-sell",
    -- TODO
    RULE_MODE_CUSTOM = "Custom price",
    -- TODO
    RULE_MODE_IGNORE = "0g (ignored)",
    -- TODO
    RULE_MARKET_MISSING = "Market rule · no AH price right now",
    -- TODO
    RULE_ALSO_SELL = "Also offer at merchant",
    -- TODO
    RULE_SOULBOUND = "Soulbound",
    -- TODO
    RULE_NO_AH = "No AH price",
    -- TODO
    RULE_APPLY = "Apply",
    -- TODO
    RULE_CUSTOM_PLACEHOLDER = "e.g. 2g 50s or 0",
    -- TODO
    RULE_CUSTOM_HINT = "Applies to every session · 0 ignores item",
    -- TODO
    RULE_CUSTOM_INVALID = "Use e.g. 2g 50s, 1.5, 50s or 0",
    -- TODO
    RULE_ZERO_TIP_TITLE = "Set to 0g",
    -- TODO
    RULE_ZERO_TIP_BODY = "For clams and boxes you open instead of selling.",
    -- TODO
    RULE_AMBIGUOUS_NOTE = "Variant unclear. Only this session's price can be changed.",
    -- TODO
    TIP_VENDOR_RULE_ACTIVE = "Always counts at the vendor price.",
    -- TODO
    TIP_MARKET_RULE_ACTIVE = "Always uses the auction price and is kept at the vendor.",
    -- TODO
    TIP_CUSTOM_RULE_ACTIVE = "Always uses your own price and is kept at the vendor.",
    -- TODO
    TIP_IGNORE_RULE_ACTIVE = "Always counts as 0g.",
    -- TODO
    RULES_BTN = "Item rules",
    -- TODO
    RULES_BTN_FMT = "Item rules · %d",
    -- TODO
    RULES_BACK = "Back",
    -- TODO
    RULES_TITLE = "Item rules",
    -- TODO
    RULES_COUNT_ONE = "1 rule",
    -- TODO
    RULES_COUNT_FMT = "%d rules",
    -- TODO
    RULES_DROP_HINT = "Drop an item from your bags here, or type /hf price [Item] 0",
    -- TODO
    RULES_EMPTY = "No rules yet. Drop an item above, or right-click loot in Session.",
    -- TODO
    RULES_EDIT_HINT = "Change the rule",
    -- TODO
    SLASH_PRICE_USAGE = "|cffffcf54/hf price [Item] auto / ah / vendor / sell / 2g50s / 0|r set item price rule",
    -- TODO
    MSG_PRICE_RULE_SET = "%s · %s",
    -- TODO
    MSG_PRICE_RULE_BOUND = "Soulbound items can't use a market rule.",
    -- TODO
    MSG_PRICE_RULE_UNSELLABLE = "This item can't be offered for automatic vendor sale.",
    -- TODO
    MSG_PRICE_RULE_LOADING = "The item is still loading. Try again in a second.",
    TIP_ACT_REMOVE_SPOT = "통계에서 장소 삭제",
    TIP_CLEAR_SPOT = "장소 삭제",
    TIP_CLEAR_SPOT_CONFIRM = "한 번 더 눌러 삭제",
    TIP_MINIMAP_EARNINGS = "수익",
    TIP_DE_EXPECTED = "마력 추출 예상액",
    TIP_DE_ALT = "그 외 (상점 / 경매)",
    TIP_DE_GAIN_PCT = "+%s (+%d%%)",
    -- CHECK  now: "Queued (%d items)"
    --        was: "Queue (%d items)"
    TIP_DE_QUEUE_FMT = "대기열 (%d개)",
    -- CHECK  now: "Stacks in this sale (%d)"
    --        was: "This click (%d slots)"
    TIP_MERCHANT_THIS_CLICK = "이번 클릭 (%d칸)",
    -- CHECK  now: "Buyback limit"
    --        was: "Buyback cap"
    TIP_MERCHANT_BUYBACK = "재매입 한도",
    TIP_MERCHANT_MORE_READY = "추가 %d개 준비됨",
    TIP_NEW_CURRENT = "현재",
    TIP_RUN_AVG = "평균 (%d회)",
    TIP_GOAL_REMAINING = "예상 시간",
    TIP_VALUATION = "HIVE Farm",
    STATS_TOTAL = "누적 수익",
    STATS_CONFIRMED = "확정액",
    STATS_AH_EST = "경매/마추 예상*",
    STATS_TIME = "총 시간",
    STATS_SPOTS_FMT = "장소 %d곳",
    STATS_SPOT_ONE = "장소 1곳",
    STATS_COSTS_NOTE = "비용 -%s",
    STATS_SHARE_SUB = "비용 차감 전 %d%%",
    STATS_COL_SPOT = "장소",
    STATS_COL_RUNS = "횟수",
    -- CHECK  now: "Safe / estimated*"
    --        was: "Safe / est.*"
    STATS_COL_SPLIT = "확정/예상*",
    STATS_COL_RATE = "시간당",
    STATS_COL_TOTAL = "합계",
    -- CHECK  now: "Spots"
    --        was: "Spot comparison"
    STATS_BY_ZONE = "장소별 비교",
    STATS_ALL = "전체",
    STATS_INST_ONLY = "인던",
    -- TODO
    STATS_SESSIONS = "Sessions",
    -- TODO
    STATS_SPOTS = "Spots",
    -- TODO
    SESSIONS_HEAD = "Past sessions",
    -- TODO
    SESSIONS_EMPTY = "Sessions you end with New show up here.",
    -- TODO
    SESSIONS_BEST = "Best rate: %s in %s",
    -- TODO
    SESSIONS_CLEARED = "Session list cleared. Your spots are still there.",
    -- TODO
    SESSIONS_REMOVE = "Remove from this list",
    -- TODO
    SESSIONS_SHARE = "Share this session",
    -- TODO
    SESSIONS_PRICES = "With the prices from the end of the session.",
    -- TODO
    DAY_TODAY = "Today",
    -- TODO
    DAY_YESTERDAY = "Yesterday",
    -- TODO
    DAY_FMT = "%d %b",
    STATS_SORT_TOTAL = "합계",
    STATS_SORT_GPH = "시간당",
    STATS_SORT_SAFE = "확정",
    -- CHECK  now: "Your first farming spot shows up here."
    --        was: "Start a farm session and your lifetime stats will build up here."
    STATS_EMPTY = "세션을 시작하면 여기에 누적 통계가 쌓입니다.",
    -- CHECK  now: "* Estimate. The sale may bring more or less."
    --        was: "* Estimate until sold."
    STATS_FOOTNOTE = "* 판매 전까지는 예상액입니다.",
    STATS_LEGEND_SAFE = "확정액 (골드 + 상점가)",
    STATS_LEGEND_AH = "경매 / 마력 추출 예상액*",
    STATS_TAG_INST = "인던",
    STATS_TAG_WORLD = "필드",
    STATS_RUNS_FMT = "%d회",
    STATS_RUN_ONE = "1회",
    STATS_TIP_RAW_LBL = "골드",
    STATS_TIP_VENDOR_LBL = "상점",
    STATS_TIP_AH_LBL = "경매/마추 예상*",
    STATS_TIP_TIME_LBL = "지역 체류 시간",
    STATS_TIP_SAFE_GPH_LBL = "확정/시",
    STATS_TIP_TOTAL_GPH_LBL = "합계/시",
    STATS_TIP_SHARE_LBL = "전체 비중",
    STATS_TIP_RUNS_LBL = "기록된 회차",
    STATS_TIP_CAP5_LBL = "시간당 5회 기준 최대",
    STATS_AVG_GPH = "평균 %s/시",
    STATS_RESET = "삭제",
    STATS_RESET_CONFIRM = "확인?",
    -- CHECK  now: "Stats cleared."
    --        was: "Lifetime stats cleared."
    MSG_STATS_CLEARED = "누적 통계를 삭제했습니다.",
    -- CHECK  now: "Order"
    --        was: "Price sources"
    SEC_PRICE_ORDER = "가격 출처",
    -- CHECK  now: "The first source with a price counts. Drag to change the order."
    --        was: "Drag to reorder. The first available price wins."
    PRICE_HINT = "드래그로 순서를 바꾸세요. 확인 가능한 첫 가격을 사용합니다.",
    SRC_TSM = "TradeSkillMaster",
    SRC_AUCTIONATOR = "Auctionator",
    SRC_NAOWH = "NaowhForever",
    SRC_AUCTIONEER = "Auctioneer",
    SRC_AUX = "auxForever",
    -- CHECK  now: "Vendor"
    --        was: "Vendor sell price"
    SRC_VENDOR = "상점 판매가",
    -- CHECK  now: "Deduct"
    --        was: "Costs & fees"
    SEC_COSTS_FEES = "비용 및 수수료",
    -- CHECK  now: "Valuation"
    --        was: "Valuation & filter"
    SEC_VALUATION_FILTER = "평가 및 필터",
    -- TODO
    SEC_ITEM_RULES = "Own prices",
    -- TODO
    PRICE_MISSING = "Not installed: %s",
    -- CHECK  now: "TSM price"
    --        was: "TSM price string"
    OPT_TSM_SOURCE = "TSM 가격식",
    -- CHECK  now: "Auction cut (5%)"
    --        was: "Subtract 5% auction cut"
    OPT_AH_CUT = "경매 수수료 5% 차감",
    -- CHECK  now: "Repairs"
    --        was: "Subtract repair costs"
    OPT_REPAIRS = "수리비 차감",
    -- CHECK  now: "Potions, ammo, reagents"
    --        was: "Subtract consumable costs"
    OPT_CONSUMABLES = "소모품 비용 차감",
    -- CHECK  now: "Soulbound gear as materials"
    --        was: "Disenchant soulbound gear"
    OPT_BOP_DE = "귀속 장비 마력 추출",
    -- CHECK  now: "When they beat the vendor price"
    --        was: "Use material value if it beats vendor."
    OPT_BOP_DE_SUB = "재료값이 상점가보다 높으면 적용합니다.",
    -- CHECK  now: "Lower value for slow sellers"
    --        was: "Low-demand BoE gear"
    OPT_TRASH_BOE = "수요가 적은 착귀 장비",
    -- CHECK  now: "BoEs that rarely sell"
    --        was: "Lower the estimate for gold per hour only."
    OPT_TRASH_BOE_SUB = "시간당 골드 추정치만 낮춥니다.",
    -- CHECK  now: "Demonic Runes at the Dark Rune price"
    --        was: "Demonic Runes as Dark Runes"
    OPT_DEMONIC_RUNE = "악마의 룬에 암흑의 룬 시세 적용",
    -- CHECK  now: "Full auction price, without the 5% cut"
    --        was: "Use the current Dark Rune auction price."
    OPT_DEMONIC_RUNE_SUB = "현재 암흑의 룬 경매가를 사용합니다.",
    DARK_RUNE_NAME = "암흑의 룬",
    TIP_DEMONIC_RUNE_INCL = "  악마의 룬 %d개 포함",
    -- CHECK  now: "Counts at the Dark Rune's auction price."
    --        was: "Valued at the current Dark Rune auction price (no 5% cut)."
    TIP_DEMONIC_RUNE_PROXY = "암흑의 룬 경매가로 계산합니다. (수수료 5% 미차감)",
    -- CHECK  now: "Minimum profit, auction and disenchant"
    --        was: "Minimum profit for auctions and disenchanting"
    OPT_MIN_PROFIT = "경매 및 마력 추출 최소 이익",
    -- CHECK  now: "The auction has to pay this much more than the vendor. Disenchanting has to beat the auction by as much."
    --        was: "Auctions must beat the vendor price by this much. If an auction pays off, materials must beat its payout by the same margin."
    OPT_MIN_PROFIT_TIP = "경매 수익이 상점가보다 이만큼 높아야 합니다. 경매가 유리하면 재료값도 경매 수익보다 같은 금액만큼 높아야 합니다.",
    -- CHECK  now: "A 10s vendor item is worth listing from %s, with the 5%% cut covered."
    --        was: "For a 10s vendor item, list at %s or more. This covers the 5%% auction cut."
    OPT_MIN_PROFIT_CUT = "상점가 10실버라면 %s 이상에 올리세요. 경매 수수료 5%%를 반영했습니다.",
    -- CHECK  now: "A 10s vendor item is worth listing from %s."
    --        was: "For a 10s vendor item, list at %s or more. The auction cut is off."
    OPT_MIN_PROFIT_NO_CUT = "상점가 10실버라면 %s 이상에 올리세요. 경매 수수료는 제외했습니다.",
    -- CHECK  now: "Loot counts from"
    --        was: "Minimum quality for stats"
    OPT_MIN_QUALITY = "통계 최소 등급",
    QUALITY_0 = "전체",
    -- CHECK  now: "Common"
    --        was: "Common+"
    QUALITY_1 = "일반 이상",
    -- CHECK  now: "Uncommon"
    --        was: "Uncommon+"
    QUALITY_2 = "고급 이상",
    -- CHECK  now: "Rare"
    --        was: "Rare+"
    QUALITY_3 = "희귀 이상",
    -- CHECK  now: "Look"
    --        was: "Appearance"
    SEC_HUD_MODE = "외형",
    SEC_HUD_BEHAVIOR = "동작",
    -- CHECK  now: "Drop alert"
    --        was: "Instances & alerts"
    SEC_HUD_INSTANCES_ALERTS = "인던 및 알림",
    TILE_ONLY = "요약창 전용",
    -- CHECK  now: "off"
    --        was: "off (frameless)"
    OPT_OPACITY_FRAMELESS = "끔 (테두리 없음)",
    -- CHECK  now: "Tile"
    --        was: "Compact tile"
    MODE_COMPACT = "요약창",
    MODE_MICRO = "미니 바",
    -- CHECK  now: "Size"
    --        was: "Scale"
    OPT_SCALE = "크기",
    OPT_OPACITY = "배경",
    -- CHECK  now: "No background"
    --        was: "Frameless HUD"
    OPT_FRAMELESS = "HUD 테두리 숨기기",
    OPT_LOCK_HUD = "위치 고정",
    OPT_COMBAT_CLICK = "전투 중 클릭 통과",
    -- CHECK  now: "Minimap button"
    --        was: "Show minimap button"
    OPT_MINIMAP = "미니맵 버튼 표시",
    OPT_AUTO_PAUSE = "자리 비움 또는 휴식 중 정지",
    -- TODO
    OPT_AUTO_START = "Start in instances",
    -- TODO
    OPT_AUTO_START_TIP = "A fresh session starts when you go in. One you paused yourself stays paused until you resume it or press New.",
    SEC_HUD_PARTS = "HUD 표시 항목",
    -- CHECK  now: "Session value"
    --        was: "Session total"
    PART_TOTAL = "세션 합계",
    -- CHECK  now: "Earnings split"
    --        was: "Breakdown of earnings"
    PART_SPLIT = "수익 상세",
    -- CHECK  now: "Run timer"
    --        was: "Run timer and recap"
    PART_RUN = "회차 시간 및 요약",
    -- CHECK  now: "Instances"
    --        was: "Instance bar (5 / hour)"
    PART_LOCKOUTS = "인던 바 (시간당 5회)",
    LOCK_AUTO = "자동",
    LOCK_ALWAYS = "항상",
    LOCK_OFF = "끔",
    -- CHECK  now: "Reset button"
    --        was: "1-click instance reset"
    PART_RESET = "인던 즉시 초기화 버튼",
    PART_DE = "마력 추출 버튼",
    -- CHECK  now: "Bag buttons"
    --        was: "Open containers or drop junk"
    PART_BAG_ACTIONS = "상자 열기 / 잡템 버리기",
    -- CHECK  now: "Show valuable drops"
    --        was: "Highlight drops from"
    PART_DROP_ALERT = "강조할 최소 등급",
    -- TODO
    PART_DROP_FROM = "From",
    -- CHECK  now: "Loot list"
    --        was: "Short drop list"
    PART_LOOT = "간략 전리품 목록",
    -- TODO
    PART_LOOT_SORT = "Sort by",
    -- TODO
    SORT_VALUE = "Value",
    -- TODO
    SORT_LATEST = "Newest",
    BIG_DROP_SAMPLE = "운명",
    DE_BTN_NAME = "마력 추출",
    DE_SHORT_NAME = "마추",
    -- CHECK  now: "Delete junk"
    --        was: "Drop junk"
    HUD_DROP_JUNK_NAME = "잡템 버리기",
    HUD_OPEN_NAME = "열기",
    -- TODO
    HUD_COMBINE_EQUIP = "Equip sword",
    -- TODO
    HUD_COMBINE_NAME = "Combine",
    -- TODO
    COMBINE_TIP_TITLE = "Combine the swords",
    -- TODO
    COMBINE_TIP_PARTS = "Individual parts",
    -- TODO
    COMBINE_TIP_EQUIP = "Equips %s. After 30 seconds you can combine, then your weapon goes back on.",
    -- TODO
    COMBINE_TIP_COOLDOWN = "In %ds you can combine both swords into %s.",
    -- TODO
    COMBINE_TIP_CHECK = "Wait until WoW shows the weapon is ready.",
    -- TODO
    COMBINE_TIP_READY = "%s is ready. Click to forge %s.",
    -- TODO
    COMBINE_TIP_READY_RESTORE = "%s is ready. Click to forge %s, then %s goes back on.",
    -- TODO
    COMBINE_TIP_COMBAT = "Wait until combat ends to combine the swords.",
    -- TODO
    COMBINE_ACT_EQUIP = "Equip sword",
    -- TODO
    COMBINE_ACT_COMBINE = "Combine swords",
    -- TODO
    COMBINE_ACT_SKIP = "Skip combine",
    -- TODO
    COMBINE_KEY_WAIT = "Cooldown",
    -- TODO
    COMBINE_ACT_WAIT = "Ready in %ds",
    -- TODO
    COMBINE_SKIP_TIP_TITLE = "Skip combine",
    -- TODO
    COMBINE_SKIP_TIP_BODY = "Skips this pair for the rest of the session.",
    DE_TIP_TITLE = "마력 추출 추천",
    DE_SKIP_TIP_TITLE = "마력 추출 건너뛰기",
    -- CHECK  now: "Keeps this item for the rest of the session."
    --        was: "Removes this item from this session's disenchant list — stays safe in your bags."
    DE_SKIP_TIP_BODY = "이번 세션의 마력 추출 목록에서만 제외합니다. 가방에는 그대로 남습니다.",
    -- CHECK  now: "Wait until combat ends to disenchant."
    --        was: "Finish combat before disenchanting."
    DE_TIP_COMBAT = "전투가 끝난 뒤 마력을 추출하세요.",
    -- CHECK  now: "Sell loot"
    --        was: "Sell vendor loot"
    MERCHANT_SELL_BTN = "상점 판매",
    MERCHANT_SELL_EMPTY_IDLE = "세션 없음",
    -- CHECK  now: "One valuable soulbound item is in here. Check it first."
    --        was: "Includes 1 rare soulbound item. Check it before selling."
    MERCHANT_SELL_TIP_BOP_ONE = "귀속 희귀 아이템 1개가 포함됩니다. 판매 전에 확인하세요.",
    -- CHECK  now: "%d valuable soulbound items are in here. Check them first."
    --        was: "Includes %d rare soulbound items. Check them before selling."
    MERCHANT_SELL_TIP_BOP_FMT = "귀속 희귀 아이템 %d개가 포함됩니다. 판매 전에 확인하세요.",
    -- CHECK  now: "Wait until combat ends to sell."
    --        was: "Finish combat first before selling."
    MERCHANT_SELL_TIP_COMBAT = "전투가 끝난 뒤 판매하세요.",
    -- CHECK  now: "No more stacks to sell."
    --        was: "No more eligible stacks in your bags."
    MERCHANT_SELL_TIP_EMPTY = "가방에 판매할 묶음이 더 없습니다.",
    -- CHECK  now: "Sells grey items and loot left from earlier sessions."
    --        was: "Start a session before farming. The button also finds grey junk and unsold farm loot from earlier sessions."
    MERCHANT_SELL_TIP_NO_SESSION = "앵벌 전에 세션을 시작하세요. 이전 세션의 회색 잡템과 팔지 않은 전리품도 찾습니다.",
    -- CHECK  now: "Delete the cheapest grey stack"
    --        was: "Drop cheapest gray junk"
    JUNK_TIP_TITLE = "가장 싼 회색 잡템 버리기",
    -- CHECK  now: "The second click within 4 seconds deletes it."
    --        was: "Check the stack first. Click again within 4 seconds to delete it."
    JUNK_TIP_CLICK = "묶음을 확인하세요. 4초 안에 다시 누르면 해당 묶음을 삭제합니다.",
    -- CHECK  now: "Wait until combat ends to delete this stack."
    --        was: "Finish combat first before dropping junk."
    JUNK_TIP_COMBAT = "전투가 끝난 뒤 잡템을 버리세요.",
    -- CHECK  now: "Open a looted container"
    --        was: "Open session containers"
    OPEN_TIP_TITLE = "이번 세션의 상자 열기",
    -- CHECK  now: "%d ready to open"
    --        was: "%d ready to open in your bags"
    OPEN_TIP_COUNT = "가방에서 열 수 있는 상자 %d개",
    -- CHECK  now: "Wait until combat ends to open this."
    --        was: "Finish combat before opening."
    OPEN_TIP_COMBAT = "전투가 끝난 뒤 여세요.",
    -- CHECK  now: "New session. The last one is under Stats."
    --        was: "Session cleared — hit Start whenever you're ready."
    MSG_SESSION_RESET = "세션 기록을 지웠습니다. 준비되면 시작을 누르세요.",
    MSG_HUD_LOCKED = "HUD 위치를 고정했습니다.",
    -- CHECK  now: "You can move the HUD again."
    --        was: "HUD unlocked — drag it wherever you like."
    MSG_HUD_UNLOCKED = "HUD 고정을 풀었습니다. 드래그로 옮기세요.",
    -- CHECK  now: "Wait until combat ends to reset."
    --        was: "You're still in combat — reset right after."
    MSG_RESET_BLOCKED_COMBAT = "전투가 끝난 뒤 초기화하세요.",
    -- CHECK  now: "Leave the instance before resetting."
    --        was: "You're still inside the instance — step out first."
    MSG_RESET_BLOCKED_INSIDE = "인던 안에 있습니다. 먼저 밖으로 나가세요.",
    -- CHECK  now: "Only the group leader can reset instances."
    --        was: "Only the group leader can reset right now."
    MSG_RESET_BLOCKED_LEADER = "파티장만 초기화할 수 있습니다.",
    -- CHECK  now: "The next visit drops off the count in %s. Shift-click Reset to try anyway."
    --        was: "Next recorded entry expires in %s. Shift-click Reset to try anyway."
    MSG_RESET_BLOCKED_CAPPED = "다음 기록은 %s 후 만료됩니다. 그래도 시도하려면 Shift를 누르고 초기화를 클릭하세요.",
    MSG_SLOT_FREED = "|cffffcf54예상 입장 %d/%d회.|r 실제 입장은 제한될 수 있습니다.",
    MSG_NEW_PB = "|cff9ef1c1최단 기록|r %s: |cffffcf54%s|r (|cff9ef1c1-%s|r)",
    -- CHECK  now: "%s switches the layout, %s opens the menu."
    --        was: "Click %sto switch layouts or %sto open the menu."
    SLASH_HELP_HEAD = "%s클릭으로 배치 변경, %s클릭으로 메뉴 열기",
    SLASH_HELP_1 = "|cffffcf54/hf|r 창 · |cffffcf54/hf show / hide|r HUD · |cffffcf54/hf swap|r 스타일",
    SLASH_HELP_2 = "|cffffcf54/hf start / pause / new|r 세션 · |cffffcf54/hf status|r 요약 · |cffffcf54/hf stats|r 통계",
    SLASH_HELP_3 = "|cffffcf54/hf reset|r 인던 · |cffffcf54/hf lock / unlock|r 위치 · |cffffcf54/hf tour|r",
    -- CHECK  now: "Tour"
    --        was: "Quick tour"
    BTN_TOUR = "빠른 안내",
    TOUR_LATER = "나중에",
    TOUR_SHOW_HUD = "HUD 표시",
    TOUR_MENU = "메뉴",
    TOUR_TITLE = "HUD 선택",
    -- TODO
    TOUR_START = "Press Start before your first pull. From then on your loot counts.",
    SEC_RUNS = "회차",
    RUNS_TAB_BEST = "최고",
    RUNS_TAB_RECENT = "최근",
    -- CHECK  now: "Finish a run to see its time and value."
    --        was: "Finished runs appear here with time and value."
    NO_RECENT_RUNS = "완료한 회차의 시간과 수익이 표시됩니다.",
    RUN_TIP_DURATION = "시간",
    RUN_TIP_VALUE = "회차 수익",
    RUN_TIP_BEST = "최단 시간",
    RUN_TIP_DELTA = "최고 대비",
    RUN_TIP_CHAR = "캐릭터",
    BTN_SHARE = "공유",
    SHARE_TIP_TITLE = "요약 공유",
    -- CHECK  now: "Loot something or finish a run first."
    --        was: "Start a session or finish a run first to share a summary."
    SHARE_TIP_EMPTY = "세션을 시작하거나 한 회차를 마친 뒤 공유하세요.",
    SHARE_ACT_SESSION = "세션 공유",
    -- CHECK  now: "Share with your guild"
    --        was: "Share to guild"
    SHARE_ACT_GUILD = "길드에 공유",
    SHARE_ACT_RUN = "직전 회차 공유",
    SHARE_ACT_THIS_RUN = "이 회차 공유",
    SHARE_CHAN_RAID = "공격대",
    SHARE_CHAN_PARTY = "파티",
    SHARE_CHAN_GUILD = "길드",
    SHARE_CHAN_SAY = "일반 대화",
    SHARE_CHAN_LOCAL = "내 화면",
    SHARE_LOCKOUTS_FMT = "%d/%d회 입장",
    SHARE_PB_TAG = "최고",
    -- CHECK  now: "Loot something or finish a run first."
    --        was: "Nothing to share yet — start a session or finish a run first."
    MSG_SHARE_EMPTY = "공유할 기록이 없습니다. 먼저 세션을 시작하거나 한 회차를 마치세요.",
    -- CHECK  now: "Only you can see this. /hf share guild sends it to your guild."
    --        was: "Only you can see this. To post to your guild, Shift-click Share or use /hf share guild."
    MSG_SHARE_LOCAL = "나에게만 표시됩니다. 길드에 올리려면 Shift+공유를 누르거나 /hf share guild를 입력하세요.",
    -- TODO
    MSG_SHARE_LOCAL_PAST = "Only you can see this, you're not in a group.",
    MSG_SHARE_COOLDOWN = "잠시 후 다시 공유하세요.",
    -- CHECK  now: "Chat is restricted. Only you can see this."
    --        was: "Chat is currently restricted — shown only to you."
    MSG_SHARE_LOCKED = "대화가 제한되어 나에게만 표시합니다.",
    -- CHECK  now: "Only you can see this. Choose party, raid, guild or say."
    --        was: "Use party, raid, guild or say — shown only to you."
    MSG_SHARE_INVALID = "party, raid, guild, say 중 하나를 사용하세요. 나에게만 표시합니다.",
    -- CHECK  now: "You can’t post to %s right now. Only you can see this."
    --        was: "Channel (%s) isn't active right now — shown only to you."
    MSG_SHARE_NO_CHAN = "현재 채널(%s)을 사용할 수 없어 나에게만 표시합니다.",
    SLASH_HELP_4 = "|cffffcf54/hf share [run] [party/raid/guild/say]|r 한 줄 요약 공유",
    SRC_GOLDWRIGHT = "Goldwright",
    -- TODO
    SRC_AHDB = "AuctionDB (AHDB)",
    -- TODO
    TSM_SOURCE_UNAVAILABLE = "Not in TSM",
    -- TODO
    TIP_TSM_MINBUYOUT = "Lowest buyout right now. Without one, DBMarket counts.",
    -- TODO
    TIP_TSM_MARKET = "Market value on your realm from recent scans.",
    -- TODO
    TIP_TSM_REGION = "Average sale price in your region.",
    -- TODO
    TIP_TSM_AHDB = "AuctionDB through TSM. You can also use AuctionDB itself in the list above.",
    -- TODO
    TIP_TSM_SOURCE_UNAVAILABLE = "Not active in TSM. The next source counts.",
    PRICE_PENDING = "시세 조회 중…",
    RUN_MEDIAN = "최근 %d회 중앙값",
    RUN_RANGE = "최저~최고",
    -- TODO
    RUN_NEWEST_FIRST = "Newest first",
    RUN_TYPICAL = "대표 기록",
    RUN_SAMPLE = "%d/3회",
    -- CHECK  now: "Only part of this run was tracked. It doesn't count towards the typical run."
    --        was: "Only part of this run was tracked. It won’t count towards the typical run."
    RUN_PARTIAL = "일부만 기록되어 대표 기록 계산에서 제외됩니다.",
    RUN_LAST = "직전 회차",
    HUD_EST = "경매/마추*",
    JUNK_CONFIRM = "묶음 삭제?",
    JUNK_TIP_ARMED = "한 번 더 누르면 이 묶음 전체가 삭제됩니다.",
    TIP_ACT_CHECK_JUNK = "묶음 확인",
    MSG_CLICK_RESET = "입장 횟수 옆 초기화 버튼을 누르세요.",
    KPI_SESSION = "세션 수익",
    -- TODO
    GOLD_RECEIVED = "Received",
    -- TODO
    GOLD_COINS = "Coins looted",
    -- TODO
    GOLD_SALES = "Vendor sales",
    -- TODO
    GOLD_UNSOLD = "Loot without a confirmed sale",
    -- TODO
    GOLD_UNSOLD_SHORT = "Not sold %s",
    -- TODO
    GOLD_EXCLUDED_SHORT = "%s not counted",
    -- TODO
    GOLD_EXCLUDED = "Includes %s from loot you filtered out or removed.",
    -- TODO
    GOLD_SUMMARY = "Received %s before expenses · Looted %s · Vendor sales %s",
    -- TODO
    TIP_RECEIVED = "Coins and confirmed sales from this session, before expenses.",
    -- TODO
    SLASH_GOLD = "|cffffcf54/hf gold|r coins, vendor sales and remaining loot value",
    -- CHECK  now: "Safe gold is coins plus loot at vendor prices, before costs."
    --        was: "Safe gold includes looted coins and items valued at vendor prices, before costs. * marks estimated auction or disenchant values."
    TIP_CONFIRMED = "확정액은 비용 차감 전 획득 골드와 전리품 상점가의 합입니다. *는 경매 또는 마력 추출 예상액입니다.",
    LOOT_WAIT = "다음 전리품이 여기에 표시됩니다.",
    -- TODO
    LOOT_PAUSED = "Press Resume to count new loot.",
    STATS_COL_TYPICAL = "대표 기록",
    -- CHECK  now: "Typical run: the middle value of your last 3 to 5 full runs."
    --        was: "The middle value of your last 3 to 5 fully tracked runs here. A rare drop has less impact than it does on the average."
    TIP_TYPICAL = "이곳에서 처음부터 끝까지 기록한 최근 3~5회의 중간값입니다. 평균보다 희귀 전리품의 영향을 덜 받습니다.",
    -- TODO
    HUD_RUN_READY_HINT = "Timer on. Loot counts from Start.",
    RUN_MEDIAN_SAFE = "확정액 중앙값",
    RUN_LEGACY = "이전 기록에는 합계만 저장되어 있습니다.",
    MERCHANT_SOLD = "%d개 판매",
    MERCHANT_KEPT = "%d개 보관",
    MERCHANT_REVIEW = "귀속 장비 확인",
    MERCHANT_REVIEW_MIX = "전리품 확인",
    MERCHANT_REVIEW_PRICE = "시세 없는 전리품 확인",
    -- CHECK  now: "Some have no auction price. Soulbound gear may be older."
    --        was: "Some drops have no auction price. Soulbound gear may be from an earlier run."
    MERCHANT_MIX_NOTE = "경매 시세가 없는 전리품이 있습니다. 귀속 장비는 이전 회차에서 얻었을 수도 있습니다.",
    MERCHANT_THIS_VISIT = "이번 방문만",
    -- CHECK  now: "These have no auction price. Pick what you want to sell."
    --        was: "No auction price for these drops. Pick what you want to sell this time."
    MERCHANT_PRICE_NOTE = "경매 시세가 없습니다. 이번에 판매할 물품을 선택하세요.",
    MERCHANT_NO_AH = "시세 없는 물품 판매",
    MERCHANT_NO_AH_WARN = "이번 방문에 경매 시세가 없는 장비를 선택했습니다.",
    MERCHANT_UNCERTAIN = "확인할 물품 %d개",
    -- CHECK  now: "Older gear can look just like your drops. Pick what you want to sell."
    --        was: "Older gear can look just like your drops. Pick only the pieces you want to sell."
    MERCHANT_REVIEW_NOTE = "기존 장비와 새 전리품이 같아 보일 수 있습니다. 팔 장비만 선택하세요.",
    MERCHANT_PICKED_VALUE = "선택 금액",
    MERCHANT_ADD = "판매 추가 (%d)",
    -- CHECK  now: "Pick first. The next click on Sell sells them."
    --        was: "Pick your items first. Click Sell on the preview to sell them."
    MERCHANT_REVIEW_HINT = "물품을 선택한 뒤 미리보기에서 판매를 누르세요.",
    MERCHANT_CHOSEN = "직접 선택",
    MERCHANT_NO_SALE = "판매할 물품 없음",
    MERCHANT_CHECKING = "가방 확인 중…",
    MERCHANT_COMPLETED = "이번 방문에 판매함",
    -- CHECK  now: "Item loading or slot locked"
    --        was: "Waiting for item data or slot"
    MERCHANT_WAITING = "아이템 정보 또는 빈칸 대기 중",
    MERCHANT_UNMATCHED = "기존 묶음, 혼합 묶음 또는 획득 기록 없음",
    MERCHANT_BETTER = "경매 또는 마력 추출이 더 유리함",
    -- CHECK  now: "Materials beat vendor, no AH price"
    --        was: "Materials pay more, AH price missing"
    MERCHANT_NO_COMPARISON = "재료값이 더 높고 경매 시세 없음",
    MERCHANT_UNKNOWN = "신뢰할 시세 없음",
    MERCHANT_PROTECTED = "보호 또는 건너뜀",
    -- CHECK  now: "Waiting for the merchant."
    --        was: "Waiting for the merchant to confirm. Any unsold stacks will be offered again."
    MERCHANT_PENDING = "상점의 판매 확인을 기다립니다. 팔리지 않은 묶음은 다시 표시됩니다.",
    -- CHECK  now: "Shift-click loot in Session to always offer it here."
    --        was: "Shift-click a drop in Session to always offer it for sale. Shift-click again to remove the rule. Older gear and mixed stacks stay protected."
    MERCHANT_TIP_MARK = "세션에서 전리품을 Shift+클릭하면 항상 판매 목록에 추가합니다. 다시 누르면 규칙이 해제됩니다. 기존 장비와 혼합 묶음은 보호됩니다.",
    START_DENIED = "입장 거부",
    DENIED_BRIEF = "입장 거부",
    -- CHECK  now: "A visit counts from entry until an hour after you leave. A reset doesn't change that."
    --        was: "Each new instance counts from entry until an hour after you leave or log out inside. A reset doesn't clear the limit."
    TIP_LOCKOUT_RULE = "새 인던은 입장부터 퇴장 또는 내부 접속 종료 후 1시간까지 집계됩니다. 초기화해도 제한은 유지됩니다.",
    -- CHECK  now: "Counted by HIVE Farm. Only WoW knows for sure."
    --        was: "These are local estimates. Only WoW can confirm entry."
    TIP_LOCKOUT_EST = "로컬 기록에 따른 추정치입니다. 실제 입장 여부는 서버에서 결정합니다.",
    -- CHECK  now: "WoW refused your last attempt. How long is unknown."
    --        was: "WoW denied your last attempt. The exact wait is unknown."
    TIP_LOCKOUT_SERVER = "마지막 입장이 거부되었습니다. 정확한 대기 시간은 알 수 없습니다.",
    SLOT_UNKNOWN = "알 수 없음",
    MERCHANT_NEXT = "다음 묶음 판매",
}

return KO
