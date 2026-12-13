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

-- 五谋荀彧：手牌少时选择奇策，否则驱虎；吞狼选敌方组合。
sgs.ai_skill_choice.thchuangxin = function(self, choices)
    if self.player:getHandcardNum() <= 2 and choices:match("qice") then return "qice" end
    return choices:match("LuaQuhu") and "LuaQuhu" or choices:split("+")[1]
end
sgs.ai_skill_invoke.thexi = function(self)
    return #self.enemies >= 2 and self.player:getHandcardNum() > 0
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
local function weimou_has_choice(choices, target)
    for _, choice in ipairs(choices:split("+")) do
        if choice == target then return true end
    end
    return false
end
sgs.ai_skill_choice.qimou = function(self, choices)
    -- 精确匹配选项，避免 beibaoju 中包含 baoju 导致失败分支误判。
    if weimou_has_choice(choices, "baoju") then
        return self.player:getHp() <= 1 and "napai" or "baoju"
    elseif weimou_has_choice(choices, "beibaoju") then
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

-- 五谋程昱：尽辅只返还友方装备；刚戾只拼低价值牌；遗志拆敌方装备。
sgs.ai_skill_invoke.baoquan = true
sgs.ai_skill_invoke.diandan = function(self)
    for _, enemy in ipairs(self.enemies) do
        if enemy:hasEquip() then return true end
    end
    return false
end
sgs.ai_skill_playerchosen.diandan = function(self, targets)
    return weimou_enemy(self, targets, "defense")
end

-- 补齐五谋扩展遗漏的主动视图技和响应技。
sgs.ai_skill_invoke.thchuangxin = function(self)
    return not self.player:isNude()
end
sgs.ai_skill_use["@@thchuangxin"] = function(self)
    local cards = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(cards, true)
    local ids = {}
    for _, card in ipairs(cards) do
        if not self.player:isLocked(card) then
            table.insert(ids, card:getEffectiveId())
            if #ids == 2 then break end
        end
    end
    if #ids == 0 then return "." end
    return "#thchuangxincard:" .. table.concat(ids, "+") .. ":"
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
    for _, enemy in ipairs(self.enemies) do
        if not enemy:isKongcheng() then
            return sgs.Card_Parse("#qimoucard:.:")
        end
    end
end
sgs.ai_skill_use_func["#qimoucard"] = function(card, use, self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    if #cards == 0 then return end
    self:sortByUseValue(cards, true)
    local target = weimou_enemy(self, self.room:getOtherPlayers(self.player), "handcard2")
    if not target or target:isKongcheng() then return end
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

local diandan_skill = {name = "diandan"}
table.insert(sgs.ai_skills, diandan_skill)
diandan_skill.getTurnUseCard = function(self)
    if self.player:getMark("@diandan") <= 0 then return nil end
    for _, enemy in ipairs(self.enemies) do
        if enemy:hasEquip() then return sgs.Card_Parse("#diandan:.:") end
    end
end
sgs.ai_skill_use_func["#diandan"] = function(card, use, self)
    local candidates = {}
    for _, enemy in ipairs(self.enemies) do
        if enemy:hasEquip() then table.insert(candidates, enemy) end
    end
    if #candidates == 0 then return end
    self:sort(candidates, "defense")
    use.card = card
    if use.to then use.to:append(candidates[1]) end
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
-- 五谋程昱：尽辅返还友方装备，刚戾按手牌质量拼点，遗志拆关键装备。

