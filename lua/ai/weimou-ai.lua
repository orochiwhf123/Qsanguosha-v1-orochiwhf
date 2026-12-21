--刚戾
sgs.ai_skill_invoke.gangshang = function(self, data) 
local damage = data:toDamage()
local source = damage.from
if source then
return not self:isFriend(source)
end
return false
end

--王佐
sgs.ai_skill_invoke.thshenzhou = true
sgs.ai_skill_playerchosen.thshenzhou = function(self, targets)
	for _,p in sgs.qlist(targets) do
			if self:isFriend(p) then
				return p
			end
			end
	return targets:first()
end

-- 五谋英智扩展 AI：优先制造牌差和额外行动，拼点使用低价值高点数牌，
-- 伤害型选择只在敌方血线或装备价值明显占优时采用。
local function weimou_enemy(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isEnemy(player) then return player end
    end
    return list[1]
end

local function weimou_thexi_has_enemy_pair(self)
    local count = 0
    for _, enemy in ipairs(self.enemies) do
        if not enemy:isKongcheng() then
            count = count + 1
            if count >= 2 then return true end
        end
    end
    return false
end

-- 五谋荀彧：双计仅在弃置后仍有手牌时发动，固定获得奇策；
-- 吞狼选敌方组合。
sgs.ai_skill_choice.thchuangxin = function(self, choices)
    if choices:match("qice") then return "qice" end
    return "."
end
sgs.ai_skill_invoke.thexi = function(self)
    return weimou_thexi_has_enemy_pair(self)
        and self.player:getHandcardNum() > 0
end
sgs.ai_skill_playerchosen.thexi = function(self, targets)
    return weimou_enemy(self, targets, "handcard")
end
sgs.ai_skill_choice.thexi = function(self, choices)
    return choices:match("exbig") and "exbig" or choices:split("+")[1]
end

-- 五谋荀攸：二张以内优先把红黑牌转成群体锦囊；愚乱优先拆来源。
sgs.ai_skill_invoke.luazhiy = true
sgs.ai_skill_playerchosen.luazhiy = function(self, targets)
    return weimou_enemy(self, targets, "defense")
end
sgs.ai_skill_playerchosen.ZHYu = function(self, targets)
    return weimou_enemy(self, targets, "handcard")
end

local weimou_shence_ai = {}
weimou_shence_ai.name = "shence"
table.insert(sgs.ai_skills, weimou_shence_ai)
weimou_shence_ai.getTurnUseCard = function(self)
    if self.player:getHandcardNum() > 2 then return nil end
    if self.player:getMark("shenceused") > 1 then return nil end
    if #self.enemies == 0 then return nil end

    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        local card_name
        if card:isRed() then
            card_name = "archery_attack"
        else
            card_name = "savage_assault"
        end
        return sgs.Card_Parse(("%s:shence[%s:%s]=%d"):format(
            card_name,
            card:getSuitString(),
            card:getNumberString(),
            card:getId()
        ))
    end
    return nil
end

-- 五谋郭嘉：奇谋按胜负选择偷牌或减伤，不主动交核心牌。
sgs.ai_skill_pindian.qimou = function(minusecard, self, requestor, maxcard)
    if self:isEnemy(requestor) then return maxcard or minusecard end
end
-- “奇谋”的低价值牌：保留值与使用值均偏低；无懈可击在本技能内按低价值处理。
local function weimou_qimou_is_low_value(self, card)
    if card:inherits("Nullification") then return true end
    if card:inherits("Peach") or card:inherits("ExNihilo") then return false end
    return self:getKeepValue(card, {}) < 3 and self:getUseValue(card) < 5
end
local function weimou_qimou_card_priority(self, card)
    if card:inherits("Nullification") then return -100 end
    return self:getKeepValue(card, {}) * 10 + self:getUseValue(card)
end
-- 奇谋成功后只有对方装备关键装备时才拿牌；数值越大优先级越高。
-- 拿牌优先级：贯石斧 > +1马 > 八卦阵 > 仁王盾。
local function weimou_qimou_key_equipment_rank(card)
    if card:inherits("GudingBlade") then return 4 end
    if card:inherits("DefensiveHorse") then return 3 end
    if card:inherits("EightDiagram") then return 2 end
    if card:inherits("RenwangShield") then return 1 end
    return 0
end
local function weimou_qimou_best_key_equipment(player)
    local best_card, best_rank = nil, 0
    for _, card in sgs.qlist(player:getEquips()) do
        local rank = weimou_qimou_key_equipment_rank(card)
        if rank > best_rank then
            best_card = card
            best_rank = rank
        end
    end
    return best_card
end
local function weimou_qimou_pindian_cards(self)
    -- 只有点数不小于10的低价值手牌才允许用于发动“奇谋”拼点。
    local cards = sgs.QList2Table(self.player:getHandcards())
    local candidates = {}
    for _, card in ipairs(cards) do
        if card:getNumber() >= 10 and weimou_qimou_is_low_value(self, card) then
            table.insert(candidates, card)
        end
    end
    table.sort(candidates, function(a, b)
        if a:getNumber() ~= b:getNumber() then return a:getNumber() > b:getNumber() end
        return weimou_qimou_card_priority(self, a) < weimou_qimou_card_priority(self, b)
    end)
    return candidates
end
local function weimou_qimou_has_low_value(self)
    for _, card in sgs.qlist(self.player:getCards("hej")) do
        if weimou_qimou_is_low_value(self, card) then return true end
    end
    return false
end
sgs.ai_skill_cardchosen.qimou = function(self, who, flags)
    local cards = sgs.QList2Table(who:getCards(flags))
    if #cards == 0 then return nil end
    if who:objectName() == self.player:objectName() then
        local low_value_cards = {}
        for _, card in ipairs(cards) do
            if weimou_qimou_is_low_value(self, card) then
                table.insert(low_value_cards, card)
            end
        end
        local pool = #low_value_cards > 0 and low_value_cards or cards
        table.sort(pool, function(a, b)
            local va = weimou_qimou_card_priority(self, a)
            local vb = weimou_qimou_card_priority(self, b)
            if va ~= vb then return va < vb end
            return a:getNumber() < b:getNumber()
        end)
        return pool[1]
    end
    local key_equipment = weimou_qimou_best_key_equipment(who)
    if key_equipment then return key_equipment end
    self:sortByKeepValue(cards, false, {})
    return cards[1]
end
local function weimou_has_choice(choices, target)
    for _, choice in ipairs(choices:split("+")) do
        if choice == target then return true end
    end
    return false
end
sgs.ai_skill_choice.qimou = function(self, choices)
    local qimou_target = self.qimou_target
    self.qimou_target = nil
    -- 精确匹配选项，避免 beibaoju 中包含 baoju 导致失败分支误判。
    if weimou_has_choice(choices, "baoju") then
        -- 成功时默认直接造成伤害，仅在目标仍装备四类关键装备之一时改为拿牌。
        if qimou_target and weimou_qimou_best_key_equipment(qimou_target) then
            return "napai"
        end
        return "baoju"
    elseif weimou_has_choice(choices, "beibaoju") then
        if weimou_qimou_has_low_value(self) then return "geipai" end
        return self.player:getHp() <= 1 and "geipai" or "beibaoju"
    end
    return choices:split("+")[1]
end

-- 五谋贾诩：同色优先失血或偷牌，异色按群体牌人数选择。
sgs.ai_skill_choice.quanbian = function(self, choices)
    if choices == "shiqutili+huodeyizhangpai" then
        for _, enemy in ipairs(self.enemies) do
            if not enemy:isNude() then return "huodeyizhangpai" end
        end
        return "shiqutili"
    elseif choices == "wjqfclone+nmrqclone" then
        local jink, slash = 0, 0
        for _, enemy in ipairs(self.enemies) do
            jink = jink + self:getCardsNum("Jink", enemy)
            slash = slash + self:getCardsNum("Slash", enemy)
        end
        return jink < slash and "wjqfclone" or "nmrqclone"
    end
    return choices:split("+")[1]
end
sgs.ai_skill_playerchosen.shiqutilixuanren = function(self, targets)
    return weimou_enemy(self, targets, "hp")
end
sgs.ai_skill_playerchosen.huodeyizhangpaixuanren = function(self, targets)
    return weimou_enemy(self, targets, "defense")
end

-- 五谋程昱：尽辅只返还友方装备。
sgs.ai_skill_invoke.baoquan = function(self, data)
    if not data then return false end
    local move = data:toCardMove()
    if not move or not move.from then return false end
    return move.from:objectName() ~= self.player:objectName()
        and self:isFriend(move.from)
end

-- 补齐五谋扩展遗漏的主动视图技和响应技。
sgs.ai_skill_invoke.thchuangxin = function(self)
    return self.player:getHandcardNum() > 1
end
sgs.ai_skill_use["@@thchuangxin"] = function(self)
    if self.player:getHandcardNum() <= 1 then return "." end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    local subcard
    for _, card in ipairs(cards) do
        if not self.player:isLocked(card) then
            subcard = card
            break
        end
    end
    if not subcard then return "." end
    return "#thchuangxincard:" .. subcard:getEffectiveId() .. ":->."
end

sgs.ai_skill_use["@@thexi"] = function(self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    if #cards == 0 then return "." end
    self:sortByUseValue(cards, true)
    local subcard = cards[1]

    local targets = {}
    for _, enemy in ipairs(self.enemies) do
        if not enemy:isKongcheng() then
            table.insert(targets, enemy)
            if #targets == 2 then break end
        end
    end
    if #targets < 2 then return "." end
    return "#thexicard:" .. subcard:getEffectiveId() .. ":->"
        .. targets[1]:objectName() .. "+" .. targets[2]:objectName()
end

sgs.ai_skill_use["@@luazhiy"] = function(self)
    local target = weimou_enemy(self, self.room:getOtherPlayers(self.player), "handcard2")
    if not target or target:isAllNude() then return "." end
    return "#luazhiy_card:.:->" .. target:objectName()
end

local qimou_skill = {name = "qimou"}
table.insert(sgs.ai_skills, qimou_skill)
qimou_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#qimoucard") or self.player:isKongcheng() then return nil end
    if #weimou_qimou_pindian_cards(self) == 0 then return nil end
    for _, enemy in ipairs(self.enemies) do
        if not enemy:isKongcheng() then
            return sgs.Card_Parse("#qimoucard:.:")
        end
    end
end
sgs.ai_skill_use_func["#qimoucard"] = function(card, use, self)
    local cards = weimou_qimou_pindian_cards(self)
    if #cards == 0 then return end
    local target = weimou_enemy(self, self.room:getOtherPlayers(self.player), "handcard2")
    if not target or target:isKongcheng() then return end
    -- 记录本次拼点目标，供奇谋成功或失败后的选择回调判断实际对象。
    self.qimou_target = target
    use.card = sgs.Card_Parse("#qimoucard:" .. cards[1]:getEffectiveId() .. ":")
    use.card:setSkillName("qimou")
    if use.to then use.to:append(target) end
end

local quanbian_skill = {name = "quanbian"}
table.insert(sgs.ai_skills, quanbian_skill)
quanbian_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#quanbiancard")
        or self.player:isKongcheng()
        or #self.enemies == 0 then
        return nil
    end
    return sgs.Card_Parse("#quanbiancard:.:")
end
sgs.ai_skill_use_func["#quanbiancard"] = function(card, use, self)
    use.card = card
end

local luaquhu_skill = {name = "LuaQuhu"}
table.insert(sgs.ai_skills, luaquhu_skill)
luaquhu_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#LuaQuhuCard") or self.player:isKongcheng() then return nil end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    if #cards == 0 then return nil end
    for _, enemy in ipairs(self.enemies) do
        if enemy:getHp() > self.player:getHp() and not enemy:isKongcheng() then
            return sgs.Card_Parse("#LuaQuhuCard:" .. cards[1]:getEffectiveId() .. ":")
        end
    end
end
sgs.ai_skill_use_func["#LuaQuhuCard"] = function(card, use, self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    if #cards == 0 then return end
    local target
    for _, enemy in ipairs(self.enemies) do
        if enemy:getHp() > self.player:getHp() and not enemy:isKongcheng() then
            target = enemy
            break
        end
    end
    if not target then return end
    use.card = sgs.Card_Parse("#LuaQuhuCard:" .. cards[1]:getEffectiveId() .. ":")
    use.card:setSkillName("LuaQuhu")
    if use.to then use.to:append(target) end
end
sgs.ai_skill_playerchosen.LuaQuhuCard = function(self, targets)
    return weimou_enemy(self, targets, "hp")
end

-- 五谋荀彧：双计按手牌与牌型需求选择，吞狼选敌方组合，王佐分配三类牌。
-- 五谋荀攸：二牌以内优先红色万箭/黑色南蛮，愚乱优先拆伤害来源。
-- 五谋郭嘉：奇谋使用低价值高点数牌，胜后偷牌，败后优先给低价值牌。
-- 五谋贾诩：权变同色取牌或失血，异色比较万箭/南蛮的有效人数。
-- 五谋程昱：尽辅返还友方装备，刚戾按手牌质量拼点。

