-- 命与灾扩展 AI
-- 采用保守目标过滤和明确的资源阈值：毒、蛊、意志等限量资源优先用于
-- 能改变行动顺序、打断核心或完成击杀的场合。

local function myz_enemy(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isEnemy(player) then return player end
    end
    return list[1]
end

local function myz_friend(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isFriend(player) then return player end
    end
    return list[1]
end

-- 吉平：蛊优先投给回合临近且难回复的敌人；濒死保留至少一枚蛊。
sgs.ai_skill_invoke.luagudu = function(self, data)
    return self.player:getMark("@gu") > 0 and #self.enemies > 0
end
sgs.ai_skill_playerchosen.luagudu = function(self, targets)
    return myz_enemy(self, targets, "hp")
end
sgs.ai_skill_use["@@luagudu"] = function(self)
    local target = myz_enemy(self, self.room:getOtherPlayers(self.player), "hp")
    if target and self.player:getMark("@gu") > 0 then
        return "#luagudu_card:.:->" .. target:objectName()
    end
    return "."
end

-- 张仪：连横优先与敌方交换牌区，韬略只防御敌方伤害牌。
sgs.ai_skill_invoke.lianheng = true
sgs.ai_skill_playerchosen.lianheng = function(self, targets)
    return myz_enemy(self, targets, "handcard")
end
-- 韬略为常时AI：技能本体询问时未传递 CardEffect，
-- 且询问时机已限定为其他角色的锦囊或杀，因此直接发动。
sgs.ai_skill_invoke.taolue = true

-- 新黄月英：灵心通常发动；巧鉴把摸牌交给最缺牌的友方。
sgs.ai_skill_invoke.newjizhi = true
sgs.ai_skill_invoke.qiaojianmubiao = function(self)
    return self.player:getHandcardNum() < self.player:getHp() + 1
end
sgs.ai_skill_invoke.qiaojianmopai = true
sgs.ai_skill_playerchosen.qiaojianxuanren = function(self, targets)
    return myz_friend(self, targets, "handcard")
end

-- 新司马懿：反馈优先拿敌方装备或保命牌；鬼才优先用同类型低价值牌改判。
sgs.ai_skill_invoke.newfankui = true
sgs.ai_skill_playerchosen.newfankui = function(self, targets)
    return myz_enemy(self, targets, "defense")
end
sgs.ai_skill_cardask["@newguicai"] = function(self)
    local judge = self.player:getTag("Judge"):toJudge()
    if not judge then return "." end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:getType() == judge.card:getType() then
            return card:getEffectiveId()
        end
    end
    if not judge:isGood() and #cards > 0 then
        return cards[1]:getEffectiveId()
    end
    return "."
end

-- 张星彩：甚贤可稳定收益；枪舞按距离和点数选择杀。
sgs.ai_skill_invoke.shenxian = true
sgs.ai_skill_invoke.qiangwu = true
sgs.ai_skill_cardask["qiangwutip"] = function(self)
    return self:getCardId("Slash") or "."
end

-- 张绣：雄乱锁敌方核心；从谏优先支援友方。
sgs.ai_skill_invoke.xiongluan = function(self)
    for _, enemy in ipairs(self.enemies) do
        if not enemy:isKongcheng() then return self.player:getHp() > 1 end
    end
    return false
end
sgs.ai_skill_playerchosen.xuanzedaomeidan = function(self, targets)
    return myz_enemy(self, targets, "handcard")
end
sgs.ai_skill_invoke.congjian = true
sgs.ai_skill_playerchosen.congjian = function(self, targets)
    return myz_friend(self, targets, "handcard")
end

-- 牛辅：五箭逐项设置资源门槛。
sgs.ai_skill_cardask["@wujianone-discard"] = function(self)
    return self:getCardId("Slash") or "."
end
sgs.ai_skill_invoke["@wujiantwo"] = function(self)
    return self.player:getHp() > 1
end
sgs.ai_skill_cardask["@wujianthree-discard"] = function(self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:inherits("TrickCard") and card:isBlack() then
            return card:getEffectiveId()
        end
    end
    return "."
end
sgs.ai_skill_cardask["@wujianfour-discard"] = function(self)
    if self.player:getHp() <= 2 then return "." end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:inherits("TrickCard") and card:isRed() then
            return card:getEffectiveId()
        end
    end
    return "."
end
sgs.ai_skill_cardask["@wujianfive-discard"] = function(self)
    local cards = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:inherits("EquipCard") then
            return card:getEffectiveId()
        end
    end
    return "."
end

-- 麹义：保持手牌最多并优先近距离目标。
sgs.ai_skill_invoke.fuqi = true
sgs.ai_cardneed.dinglue = function(to, card)
    return to:getHandcardNum() < to:getHp() + 1 and card:getTypeId() ~= sgs.Card_Equip
end

-- 狄青：定略只替换真正低价值的已摸牌。
-- 原本已有闪时，新摸到的闪可替换；酒和无懈可击视为低价值。
local function myz_has_original_jink(self)
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if card:inherits("Jink")
            and not self.player:hasFlag("dinglueCard:" .. card:getId()) then
            return true
        end
    end
    return false
end

local function myz_dinglue_is_replaceable(self, card)
    if card:inherits("Analeptic") or card:inherits("Nullification") then
        return true
    end
    if card:inherits("Jink") then
        return myz_has_original_jink(self)
    end
    if card:inherits("Peach") or card:inherits("ExNihilo") then
        return false
    end
    if self:getKeepValue(card, {}) >= 3 then return false end
    if self:getUseValue(card) >= 5 then return false end
    return true
end

sgs.ai_skill_invoke.dinglue = function(self)
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if self.player:hasFlag("dinglueCard:" .. card:getId())
            and myz_dinglue_is_replaceable(self, card) then
            return true
        end
    end
    return false
end
sgs.ai_skill_playerchosen.dinglue = function(self, targets)
    return myz_enemy(self, targets, "defense")
end
sgs.ai_skill_use["@dinglue"] = function(self)
    local marked = {}
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if self.player:hasFlag("dinglueCard:" .. card:getId())
            and myz_dinglue_is_replaceable(self, card) then
            table.insert(marked, card)
        end
    end
    if #marked == 0 then return "." end
    self:sortByKeepValue(marked, false, {})
    local ids = {}
    for _, card in ipairs(marked) do
        table.insert(ids, card:getEffectiveId())
        if #ids >= 2 then break end
    end
    return "#dinglue:" .. table.concat(ids, "+") .. ":->."
end

-- 狄青：骁勇会让普通梅花杀、南蛮和万箭的伤害减为0，因此不响应。
-- 梅花决斗仍走普通的响应逻辑；酒杀伤害即使减1后仍会受伤，仍应响应。
local function myz_xiaoyong_ignores_club_aoe(self, data)
    if not self.player:hasSkill("xiaoyong") or not data then return false end
    local effect = data:toCardEffect()
    return effect and effect.card and effect.card:getSuit() == sgs.Card_Club
end

local myz_original_savage_cardask = sgs.ai_skill_cardask["savage-assault-slash"]
sgs.ai_skill_cardask["savage-assault-slash"] = function(self, data, pattern, target)
    if myz_xiaoyong_ignores_club_aoe(self, data) then return "." end
    return myz_original_savage_cardask(self, data, pattern, target)
end

local myz_original_archery_cardask = sgs.ai_skill_cardask["archery-attack-jink"]
sgs.ai_skill_cardask["archery-attack-jink"] = function(self, data, pattern, target)
    if myz_xiaoyong_ignores_club_aoe(self, data) then return "." end
    return myz_original_archery_cardask(self, data, pattern, target)
end

local myz_original_slash_jink = sgs.ai_skill_cardask["slash-jink"]
sgs.ai_skill_cardask["slash-jink"] = function(self, data, pattern, target)
    if self.player:hasSkill("xiaoyong") and data then
        local effect = data:toSlashEffect()
        local slash = effect and effect.slash
        if slash and slash:getSuit() == sgs.Card_Club
            and not slash:hasFlag("drank") then
            return "."
        end
    end
    return myz_original_slash_jink(self, data, pattern, target)
end

-- 刘谌：先用其他可用牌，剩余手牌作为最后的战绝【决斗】打出。
local zhanjue_skill = {}
zhanjue_skill.name = "zhanjuevs"
table.insert(sgs.ai_skills, zhanjue_skill)
zhanjue_skill.getTurnUseCard = function(self)
    if self.myz_suppress_zhanjue then return nil end
    if self.player:getMark("zhanjuewin") >= 2 or self.player:isKongcheng() then return nil end
    local subcards = {}
    for _, card in sgs.qlist(self.player:getHandcards()) do
        table.insert(subcards, card:getEffectiveId())
    end
    if #subcards == 0 then return nil end
    return sgs.Card_Parse(
        "duel:zhanjuevs[no_suit:0]=" .. table.concat(subcards, "+")
    )
end

-- 先按原逻辑规划不含战绝的出牌；只要还有可正常使用的牌，就本轮不发动战绝。
-- 其他牌处理完后重新规划，才允许把当时剩余的全部手牌作为战绝【决斗】。
local myz_original_get_turn_use = SmartAI.getTurnUse
function SmartAI:getTurnUse()
    if self.player:hasSkill("zhanjuevs") then
        self.myz_suppress_zhanjue = true
        local normal_turn_use = myz_original_get_turn_use(self)
        self.myz_suppress_zhanjue = nil
        if #normal_turn_use > 0 then return normal_turn_use end
    end
    return myz_original_get_turn_use(self)
end

-- 武将策略索引：
-- 吉平：蛊优先投放给回合临近和难回复的敌人，濒死保留自救资源。
-- 张仪：连横交换区域牌，韬略只对敌方攻击判定。
-- 新黄月英：灵心稳定摸牌，巧鉴把额外摸牌交给缺牌友方。
-- 新司马懿：反馈拿敌方装备或保命牌，鬼才只在关键判定使用。
-- 张星彩：枪舞按点数、距离和目标数选择杀。
-- 张绣：雄乱锁敌方核心，从谏优先支援友方。
-- 牛辅：五箭按击杀、装备和群体收益逐项设置资源门槛。
-- 麹义：保持最高手牌以触发骄恣，优先近距离目标。
-- 狄青：保留梅花伤害牌，定略换掉低效用牌。
-- 刘谌：优先使用其他可用手牌，最后再将剩余手牌当决斗发动战绝。
