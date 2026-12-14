--雙雄
sgs.ai_skill_invoke.wqshuangxiong = function(self, data)
    if not data then return false end
    local effect = data:toSlashEffect()
    return effect and effect.to and not self:isFriend(effect.to)
end

-- 方天：五霸吕布优先装备方天画戟，并在装备前不出杀
local function wuqun_has_halberd_in_hand(player)
    for _, card in sgs.qlist(player:getHandcards()) do
        if card:inherits("Halberd") then
            return true
        end
    end
    return false
end

local old_use_equip_card = SmartAI.useEquipCard

function SmartAI:useEquipCard(card, use)
    if self.player:hasSkill("fangtian") then
        local has_halberd = self.player:hasWeapon("halberd")
        local halberd_in_hand = wuqun_has_halberd_in_hand(self.player)

        if card:inherits("Halberd") then
            if not has_halberd then
                use.card = card
                return
            end
        elseif card:inherits("Weapon") and (has_halberd or halberd_in_hand) then
            return
        end
    end

    return old_use_equip_card(self, card, use)
end

local old_use_basic_card = SmartAI.useBasicCard

function SmartAI:useBasicCard(card, use)
    if self.player:hasSkill("fangtian")
        and self.player:getPhase() == sgs.Player_Play
        and card:inherits("Slash")
        and not self.player:hasWeapon("halberd")
        and wuqun_has_halberd_in_hand(self.player) then
        return
    end

    return old_use_basic_card(self, card, use)
end

local old_use_skill_card = SmartAI.useSkillCard

function SmartAI:useSkillCard(card, use)
    if self.player:hasSkill("fangtian")
        and self.player:getPhase() == sgs.Player_Play
        and card:inherits("Slash")
        and not self.player:hasWeapon("halberd")
        and wuqun_has_halberd_in_hand(self.player) then
        return
    end

    return old_use_skill_card(self, card, use)
end

local old_halberd_value = sgs.ai_weapon_value.halberd

sgs.ai_weapon_value.halberd = function(self, enemy)
    -- 只有拥有“方天”技能才生效
    if self.player:hasSkill("fangtian") then
        -- 无 enemy 参数时是整体评估，返回一个极高的值
        -- 有 enemy 参数时不再额外叠加，避免重复累加
        if not enemy then
            return 10000
        end
        return 0
    end

    -- 其他角色沿用原有评估逻辑
    if old_halberd_value then
        return old_halberd_value(self, enemy)
    end
    return 0
end



-- 调整出牌优先级，确保方天画戟优先装备
local new_getDynamicUsePriority = SmartAI.getDynamicUsePriority

function SmartAI:getDynamicUsePriority(card)
    local value = new_getDynamicUsePriority(self, card)
    if card and self.player:hasSkill("fangtian") then
        local has_halberd = self.player:hasWeapon("halberd")
        local halberd_in_hand = wuqun_has_halberd_in_hand(self.player)

        -- 方天画戟本身优先级极高
        if card:inherits("Halberd") then
            if not has_halberd then
                return value + 10000
            end
        end

        -- 方天画戟尚未装备时，不出普通【杀】或技能转化的【杀】
        if self.player:getPhase() == sgs.Player_Play
            and card:inherits("Slash")
            and not has_halberd
            and halberd_in_hand then
            return -10000
        end

        -- 如果手牌中有方天画戟，则其他武器优先级降低，避免先装其他武器
        if halberd_in_hand and card:inherits("Weapon") then
            return value - 10000
        end
    end
    return value
end

-- 五霸群雄扩展 AI。
-- 五霸华雄：魔武、将才均以收益明确的敌方杀和伤害为优先。
sgs.ai_skill_invoke.hxwenjiu = true
sgs.ai_skill_invoke.hxmojiang = true

-- 五霸双雄：装备牌转决斗只在低价值或重复装备时可接受。
local juezhan_skill = {}
juezhan_skill.name = "juezhan"
table.insert(sgs.ai_skills, juezhan_skill)
juezhan_skill.getTurnUseCard = function(self)
    if #self.enemies == 0 then return nil end
    local candidates = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(candidates, true)
    for _, card in ipairs(candidates) do
        if card:inherits("EquipCard")
            and (self:getSameEquip(card) or self:getUseValue(card) < 4) then
            return sgs.Card_Parse(("duel:juezhan[%s:%s]=%d"):format(
                card:getSuitString(), card:getNumberString(), card:getId()
            ))
        end
    end
    return nil
end

-- 五霸董卓：暴君只在黑色即时锦囊指向自己且手牌不等于体力时发动。
sgs.ai_skill_invoke.baojun = function(self)
    return self.player:getHandcardNum() ~= self.player:getHp()
end

-- 技能构造时会移除 $，实际传给 AI 的技能名是 qiangjie_trs。
sgs.ai_skill_invoke.qiangjie_trs = function(self, data)
    local damage = data and data:toDamage()
    return damage and damage.to and not damage.to:isAllNude()
end

-- 五霸袁绍：将令只请求有杀的友方补刀。
sgs.ai_skill_invoke.budao = function(self)
    for _, friend in ipairs(self.friends_noself) do
        if self:getCardsNum("Slash", friend) > 0 then return true end
    end
    return false
end
sgs.ai_skill_playerchosen.budao = function(self, targets)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    for _, player in ipairs(list) do
        if self:isFriend(player) and self:getCardsNum("Slash", player) > 0 then
            return player
        end
    end
    return nil
end

-- 五霸华雄：魔武、将才围绕高价值杀和伤害触发，保留足够防御牌。
-- 五霸双雄：低价值装备转决斗，伤害后拆敌方防具、距离装备和保命牌。
-- 五霸吕布：方天画戟优先装备，装备前不出任何形式的杀，装备后不换武器。
-- 五霸董卓：被动手牌上限和群雄主公联动，通用 AI 足够，重点保留群雄友方。
-- 五霸袁绍：将令寻找有杀友方补刀，名门与威仪只修正群体牌和杀的价值。
