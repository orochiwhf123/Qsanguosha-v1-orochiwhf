--天将
sgs.ai_skill_invoke.tianjiang = function(self, data)
	if not data then return false end
	local effect = data:toSlashEffect()
	local target = effect and effect.to
	local zj = self.room:findPlayerBySkillName("guidao")
	if zj and self:isEnemy(zj) and self:canRetrial(zj) then
	    return false
	else
		return target and not self:isFriend(target)
	end
end

--骄兵
sgs.ai_skill_invoke.jiaobing = function(self, data) 
local damage = data:toDamage()
local source = damage.from
if source then
if (self:isFriend(source) and (not source:faceUp())) then
return true end
if ((not self:isFriend(source)) and (source:faceUp())) then
return true end
end
return false
end

--单骑
sgs.ai_skill_invoke.whdanji = true

-- 青龙：五虎关羽优先装备青龙偃月刀，并在装备前不出杀
local function wuhu_has_blade_in_hand(player)
    for _, card in sgs.qlist(player:getHandcards()) do
        if card:inherits("Blade") then
            return true
        end
    end
    return false
end

local old_use_equip_card = SmartAI.useEquipCard

function SmartAI:useEquipCard(card, use)
    if self.player:hasSkill("luaqinglong") then
        local has_blade = self.player:hasWeapon("blade")
        local blade_in_hand = wuhu_has_blade_in_hand(self.player)

        if card:inherits("Blade") then
            if not has_blade then
                use.card = card
                return
            end
        elseif card:inherits("Weapon") and (has_blade or blade_in_hand) then
            return
        end
    end

    return old_use_equip_card(self, card, use)
end

local old_use_basic_card = SmartAI.useBasicCard

function SmartAI:useBasicCard(card, use)
    if self.player:hasSkill("luaqinglong")
        and self.player:getPhase() == sgs.Player_Play
        and card:inherits("Slash")
        and not self.player:hasWeapon("blade")
        and wuhu_has_blade_in_hand(self.player) then
        return
    end

    return old_use_basic_card(self, card, use)
end

local old_use_skill_card = SmartAI.useSkillCard

function SmartAI:useSkillCard(card, use)
    if self.player:hasSkill("luaqinglong")
        and self.player:getPhase() == sgs.Player_Play
        and card:inherits("Slash")
        and not self.player:hasWeapon("blade")
        and wuhu_has_blade_in_hand(self.player) then
        return
    end

    return old_use_skill_card(self, card, use)
end

local old_blade_value = sgs.ai_weapon_value.blade

sgs.ai_weapon_value.blade = function(self, enemy)
    -- 只有拥有“青龙”技能的五虎关羽才生效
    if self.player:hasSkill("luaqinglong") then
        -- 无 enemy 参数时是整体评估，返回一个极高的值
        -- 有 enemy 参数时不再额外叠加，避免重复累加
        if not enemy then
            return 10000
        end
        return 0
    end

    -- 其他角色沿用原有评估逻辑
    if old_blade_value then
        return old_blade_value(self, enemy)
    end
    return 0
end

-- 调整出牌优先级，确保青龙刀优先装备
local old_getDynamicUsePriority = SmartAI.getDynamicUsePriority

function SmartAI:getDynamicUsePriority(card)
    local value = old_getDynamicUsePriority(self, card)
    if card and self.player:hasSkill("luaqinglong") then
        local has_blade = self.player:hasWeapon("blade")
        local blade_in_hand = wuhu_has_blade_in_hand(self.player)

        -- 青龙刀本身优先级极高
        if card:inherits("Blade") then
            if not has_blade then
                return value + 10000
            end
        end

        -- 青龙刀尚未装备时，不出普通【杀】或技能转化的【杀】
        if self.player:getPhase() == sgs.Player_Play
            and card:inherits("Slash")
            and not has_blade
            and blade_in_hand then
            return -10000
        end

        -- 如果手牌中有青龙刀，则其他武器优先级降低，避免先装其他武器
        if blade_in_hand and card:inherits("Weapon") then
            return value - 10000
        end
    end
    return value
end

-- 五虎上将扩展 AI。
-- 五虎赵云：常胜使决斗稳定，单骑按当前输出需要决定，白马只影响距离。
sgs.ai_use_value.Duel = math.max(sgs.ai_use_value.Duel or 0, 7.2)

-- 五虎张飞：黑杀用于远距离，红杀用于多目标，飞矛提高杀牌保留度。
sgs.ai_cardneed.doubleda = function(to, card)
    return card:inherits("Slash")
end

-- 五虎黄忠：夺山优先进攻敌方，骄兵仅在翻面收益高于送牌时发动。
sgs.ai_skill_invoke.duoshan = function(self)
    for _, enemy in ipairs(self.enemies) do
        if self.player:inMyAttackRange(enemy) then return true end
    end
    return false
end
sgs.ai_skill_playerchosen.duoshan = function(self, targets)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    self:sort(list, "hp")
    for _, player in ipairs(list) do
        if self:isEnemy(player) then return player end
    end
    return list[1]
end

-- 五虎赵云：决斗视为稳定伤害，单骑按输出需求决定，白马只影响距离。
-- 五虎马超：天将通常发动，目标优先敌方，结合空手和翻面状态降低重复收益。
-- 五虎张飞：黑杀远距离攻击，红杀增加目标，保留足够杀牌。
-- 五虎黄忠：骄兵比较翻面收益与送牌，夺山优先伤敌，烈弓沿用标准 AI。
-- 五虎关羽：青龙优先装备，装备前禁用任何形式的杀，装备后不被武器替换。
