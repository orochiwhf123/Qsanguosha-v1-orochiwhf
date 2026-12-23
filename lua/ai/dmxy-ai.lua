--刘表
--自守
sgs.ai_skill_invoke.Y_zishou = function(self,data)
    local x = self.player:getLostHp()
	local y = self.player:getHp()
	local j,s,p,n= 0,0,0,0
    for _,card in sgs.qlist(self.player:getHandcards()) do
		if card:inherits("Jink") then 
		    j = j + 1
		elseif card:inherits("Slash") then
		    s = s + 1
		elseif card:inherits("Nullification") then
			n = n + 1
		elseif card:inherits("Peach") then
			p = p + 1
		end
	end
	local can_use_slash = false
	if s > 0 then
		for _, enemy in ipairs(self.enemies) do
			if self.player:canSlash(enemy) then
				can_use_slash = true
				break
			end
		end
	end
	if x>=2 then return true
	elseif x==1 then
	    if can_use_slash then
		    if y>=(j+s+n) then 
			    return true 
			end
        elseif y>(j+s+n) then 
		    return true
        end			
    elseif x<1 then
		if can_use_slash then
			if (y-(j+s+n+p))>=2 then 
			    return true 
			end
		elseif (y-(j+s+n+p))>2 then 
		    return true
		end
	end
	return false
end

--养政
sgs.ai_skill_invoke.Y_yangzheng = function(self, data)
    if #self.friends_noself >0 then
        local x = self.player:getHandcardNum()
		local y = self.player:getHp()
        if x >=y then
            return true
		end
    end
    return false	
end

sgs.ai_skill_use["@@Y_yangzheng"] = function(self, prompt)
    if self.player:getMark("Y_yzRec")==1 then return "." end
	local cards = self.player:getCards("h")
	self:sort(self.friends_noself,"defense")
	for _,friend in ipairs(self.friends_noself) do
		if not friend:containsTrick("indulgence")then
			for _,card in sgs.qlist(cards) do
			    return "#Y_yangzhengcard:"..card:getId()..":->".. friend:objectName()
			end
		end
	end
	return "."
end
-------------------界关羽-义绝

--	分析：为了能让电脑玩家主动使用这个视为技，依然要对信息表和getTurnUseCard函数进行相应的处理：
local jiexian_yijue_skill = {}
jiexian_yijue_skill.name = "jiexian_yijue"
table.insert(sgs.ai_skills, jiexian_yijue_skill)
jiexian_yijue_skill.getTurnUseCard = function(self, inclusive)
end


jiexian_yijue_skill.getTurnUseCard = function(self, inclusive)
	if not self.player:hasUsed("#jiexian_yijueCard") and not self.player:isKongcheng() then
		local maxcard = self:getMaxCard(self.player)
		if maxcard then
			return sgs.Card_Parse("#jiexian_yijueCard:" .. maxcard:getEffectiveId() .. ":")
		end
	end
end


--	接下来就可以填充卡牌使用结构体use参数了，方法是：
sgs.ai_skill_use_func["#jiexian_yijueCard"] = function(card, use, self)
	local target = nil
	self:sort(self.enemies)
	target = self.enemies[1]
	if target and (not target:isKongcheng()) then
		local card_id = card:getEffectiveId()
		if card_id < 0 then return end
		local card_str = "#jiexian_yijueCard:"..card_id..":->"..target:objectName()
		local acard = sgs.Card_Parse(card_str)
		if not acard then return end
		use.card = acard
		if use.to then
			use.to:append(target)
		end
	end
end
-------------------------------------------------

function sgs.ai_skill_pindian.jiexian_yijue(minusecard, self, requestor)
	if self:isFriend(requestor) then return end
	if (requestor:getHandcardNum() >= 1) then return minusecard end
end

sgs.ai_cardneed.jiexian_yijue = sgs.ai_cardneed.bignumber

sgs.ai_card_intention.jiexian_yijueCard = 50

sgs.dynamic_value.control_card.jiexian_yijueCard = true

sgs.ai_use_value.jiexian_yijueCard = 9.9

sgs.ai_use_priority.jiexian_yijueCard = 9.9

sgs.ai_chaofeng.jiexian_guanyu = 2
--	至此，电脑玩家就可以正确使用技能卡发动技能了。

--	至于为什么在添加卡牌使用目标时，先要判断use.to是否存在，那涉及到了更多AI系统处理机制的问题，
--	简单地说就是，这个表sgs.ai_skill_use_func在AI系统的其他部分也会用到，
--	而use.to只是在具体使用技能卡的这部分内容中存在，为了区别和避免出错，才要有如此写法。

-- 德玛西亚扩展 AI：优先保护友方、拆敌方关键牌，限定技只在收益明确时使用。
local function dmxy_enemy(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isEnemy(player) then return player end
    end
    return list[1]
end

local function dmxy_friend(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isFriend(player) then return player end
    end
    return list[1]
end

-- 令东来（$lingdonglai）：玄功优先转移致命或高价值伤害，收尸优先复制主动进攻技能。
sgs.ai_skill_invoke.xuanwo = function(self)
    return self.player:getHp() <= 2 or #self.enemies > 1
end
sgs.ai_skill_playerchosen["#tashe_target"] = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end
sgs.ai_skill_choice.baiban = function(self, choices)
    if choices:match("jiangg") then return "jiangg" end
    return choices:split("+")[1]
end
sgs.ai_skill_choice.eatdeath = function(self, choices)
    for _, skill_name in ipairs({
        "wusheng", "paoxiao", "tieji", "longdan", "jizhi",
        "fankui", "ganglie", "luoyi", "rende"
    }) do
        if choices:match(skill_name) then return skill_name end
    end
    return choices:split("+")[1]
end

-- 社长：凯撒波优先拆敌方装备，烈风拳与觉醒由通用牌效配合。
sgs.ai_skill_playerchosen.kaisabo = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end
sgs.ai_skill_invoke.baqi = function(self)
    return self.player:getHp() <= 1 and #self.enemies > 0
end

-- Ω社长：血腥屠戮追求多目标，天国之门用于敌方总牌量高时。
sgs.ai_skill_invoke.thkunyi = function(self)
    local card_count = 0
    for _, enemy in ipairs(self.enemies) do
        card_count = card_count + enemy:getCardCount(true)
    end
    return card_count >= 6 and self.player:getHp() > 3
end

-- 八神庵/暴走八神：翻面与八稚女只给高威胁敌人。
sgs.ai_skill_playerchosen.touhou_demacia = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end
sgs.ai_skill_playerchosen.ChsJuehun = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end
sgs.ai_skill_invoke.thxiangang = function(self)
    return self.player:getHp() <= 2 or self.player:getHandcardNum() <= 1
end

-- 阿修罗：意志/刻印保持资源价值，杀意用于拆核心牌。
sgs.ai_skill_invoke.shayi = function(self)
    return #self.enemies > 0 and not self.player:isNude()
end
sgs.ai_skill_playerchosen.shayi = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end

-- 剑魂：武器精通只在高价值剑技可用时发动，取剑优先满足距离与防具。
sgs.ai_skill_invoke.dnfjingtong = function(self, data)
    return data ~= nil
end
sgs.ai_skill_choice.wanjianguizong = function(self, choices)
    if choices:match("bumo") then return "bumo" end
    return choices:split("+")[1]
end

-- 狂战士：嗜血只在可击杀或自己有自救资源时使用。
sgs.ai_skill_invoke.shixue = function(self)
    return self.player:getHp() > 1 and self:getAllPeachNum() > 0
end
sgs.ai_skill_invoke.hongyanjuexing = function(self)
    return self.player:getHp() <= 1 and #self.enemies > 0
end

-- 鬼泣：四阵按目标类别和自身需求配色，凯贾优先防止致命伤。
sgs.ai_skill_playerchosen.sizhen = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end
sgs.ai_skill_choice.sizhen = function(self, choices)
    if choices == "hong+lv+bin+zi" then
        if self.player:isWounded() then return "hong" end
        for _, enemy in ipairs(self.enemies) do
            if not enemy:isNude() then return "lv" end
        end
        return "zi"
    elseif choices == "huixue+shangxian" then
        return self.player:isWounded() and "huixue" or "shangxian"
    elseif choices == "rengpai+rangnina" then
        return "rengpai"
    elseif choices == "fanmian+liushitili" then
        return self.player:getHp() > 1 and "fanmian" or "liushitili"
    elseif choices == "beisha+beijuedou" then
        return self:getCardsNum("Jink") > 0 and "beisha" or "beijuedou"
    end
    return choices:split("+")[1]
end
sgs.ai_skill_invoke.kaijia = function(self, data)
    if not data then return false end
    local damage = data:toDamage()
    return damage and damage.to
        and damage.to:objectName() == self.player:objectName()
        and damage.damage >= self.player:getHp()
end

-- 冯强：怒意狂击用于补刀或拆关键防御，暴走加伤只打高价值目标。
sgs.ai_skill_invoke.celou = function(self)
    return #self.enemies > 0 and self.player:getHp() > 1
end
sgs.ai_skill_playerchosen.celou = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end

-- 陈昊：学霸弃一张低价值牌，选择有手牌的敌人与缺牌友方交换。
-- 学霸是视图技，必须注册到 sgs.ai_skills，并构造 #xueba_card 才能被 AI 主动使用。
local function xueba_targets(self)
    local players = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    if #players < 2 then return nil end

    self:sort(players, "handcard2")
    local receiver
    for _, player in ipairs(players) do
        if not player:isKongcheng() and self:isEnemy(player) then
            receiver = player
            break
        end
    end
    if not receiver then return nil end

    local givers = {}
    for _, player in ipairs(players) do
        if player:objectName() ~= receiver:objectName()
            and self:isFriend(player) then
            table.insert(givers, player)
        end
    end
    if #givers == 0 then return nil end
    self:sort(givers, "handcard")
    return receiver, givers[1]
end

local xueba_skill = {name = "xueba"}
table.insert(sgs.ai_skills, xueba_skill)
xueba_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#xueba_card") or self.player:isNude() then
        return nil
    end
    local first, second = xueba_targets(self)
    if not first or not second then return nil end
    return sgs.Card_Parse("#xueba_card:.:")
end

sgs.ai_skill_use_func["#xueba_card"] = function(card, use, self)
    local first, second = xueba_targets(self)
    if not first or not second then return end

    local cards = sgs.QList2Table(self.player:getCards("he"))
    if #cards == 0 then return end
    self:sortByUseValue(cards, true)

    local discarded = cards[1]
    if self.player:getHp() <= 1 and discarded:inherits("Peach") then
        for _, candidate in ipairs(cards) do
            if not candidate:inherits("Peach") then
                discarded = candidate
                break
            end
        end
        if discarded:inherits("Peach") then return end
    end

    use.card = sgs.Card_Parse("#xueba_card:" .. discarded:getEffectiveId() .. ":")
    use.card:setSkillName("xueba")
    if use.to then
        use.to:append(first)
        use.to:append(second)
    end
end

-- 林宜森：拆取优先敌方延时锦囊、装备和保命手牌。
sgs.ai_skill_invoke.yisenone = function(self)
    return self:getCardsNum("TrickCard") > 0 or self:getCardsNum("EquipCard") > 0
end
sgs.ai_skill_invoke.yisentwo = function(self)
    return self.player:getCardCount(true) > 1
end

-- 卢威·喵眼：观看手牌最多的敌人，把其中价值最高的合法牌交给缺牌友方。
-- 喵眼连续调用两次 askForPlayerChosen，因此用阶段状态区分观看目标和收牌目标。
local function luwei_zhy_view_target(self)
    local players = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    self:sort(players, "handcard2")
    for _, player in ipairs(players) do
        if not player:isKongcheng() and self:isEnemy(player) then
            return player
        end
    end
end

local function luwei_zhy_receive_target(self, targets)
    local players = sgs.QList2Table(targets)
    self:sort(players, "handcard")
    for _, player in ipairs(players) do
        if self:isFriend(player) then return player end
    end
    return players[1]
end

local function luwei_zhy_playerchosen(self, targets)
    if self.luwei_zhy_stage ~= "give" then
        self.luwei_zhy_stage = "give"
        local target = luwei_zhy_view_target(self)
        if target then return target end
    end

    self.luwei_zhy_stage = nil
    return luwei_zhy_receive_target(self, targets)
end

local function luwei_zhy_can_invoke(self)
    self.luwei_zhy_stage = nil
    return luwei_zhy_view_target(self) ~= nil
end

sgs.ai_skill_invoke.ZHYuu = luwei_zhy_can_invoke
sgs.ai_skill_invoke["#ZHY"] = luwei_zhy_can_invoke
sgs.ai_skill_playerchosen.ZHYuu = luwei_zhy_playerchosen
sgs.ai_skill_playerchosen["#ZHY"] = luwei_zhy_playerchosen

local function luwei_zhy_best_card(self, card_ids, inherit_name)
    local cards = {}
    for _, card_id in ipairs(card_ids) do
        local card = sgs.Sanguosha:getCard(card_id)
        if card and card:inherits(inherit_name) then
            table.insert(cards, card)
        end
    end
    self:sortByUseValue(cards)
    return cards[1] and cards[1]:getEffectiveId() or -1
end

sgs.ai_skill_askforag.ZHYuu = function(self, card_ids)
    return luwei_zhy_best_card(self, card_ids, "BasicCard")
end
sgs.ai_skill_askforag["#ZHY"] = function(self, card_ids)
    return luwei_zhy_best_card(self, card_ids, "TrickCard")
end

-- 卢威·不知火：将一张低价值牌转化为无视距离的无色火杀，
-- 仅攻击可被技能选中的敌人，避免为少量收益消耗桃等保命牌。
local luwei_buzhihuo_target = function(self)
    local players = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    self:sort(players, "hp")
    for _, player in ipairs(players) do
        if self:isEnemy(player) and self.player:canSlash(player, false) then
            return player
        end
    end
end

local luwei_buzhihuo_skill = {name = "buzhihuo_vs"}
table.insert(sgs.ai_skills, luwei_buzhihuo_skill)
luwei_buzhihuo_skill.getTurnUseCard = function(self)
    if self.player:hasFlag("buzhihuo_used")
        or self.player:isNude()
        or not luwei_buzhihuo_target(self) then
        return nil
    end
    return sgs.Card_Parse("#buzhihuo_card:.:")
end

sgs.ai_skill_use_func["#buzhihuo_card"] = function(card, use, self)
    local target = luwei_buzhihuo_target(self)
    if not target then return end

    local cards = sgs.QList2Table(self.player:getCards("he"))
    if #cards == 0 then return end
    self:sortByUseValue(cards, true)

    local chosen
    for _, candidate in ipairs(cards) do
        -- 不能把闪交给目标来抵消本次火杀，也避免送出桃、酒帮助其自救。
        if not candidate:inherits("Jink")
            and not candidate:inherits("Peach")
            and not candidate:inherits("Analeptic") then
            chosen = candidate
            break
        end
    end
    if not chosen then return end

    use.card = sgs.Card_Parse("#buzhihuo_card:" .. chosen:getEffectiveId() .. ":")
    use.card:setSkillName("buzhihuo_vs")
    if use.to then use.to:append(target) end
end

-- 张彦君：祝福优先给缺牌友方，至少两张时追求回赠。
sgs.ai_skill_invoke.bangzhu_vs = function(self)
    return self.player:getCardCount(true) > self.player:getHp()
end
sgs.ai_skill_playerchosen.bangzhu_vs = function(self, targets)
    return dmxy_friend(self, targets, "handcard")
end
sgs.ai_skill_choice.bangzhu_vs = function(self, choices)
    return choices:match("GiveCard") and "GiveCard" or choices:split("+")[1]
end

-- 王海峰：星河按敌方闪/杀数量选 AOE，论道按花色选择最高收益。
sgs.ai_skill_invoke.xinghe = function(self)
    return #self.enemies >= 2
end
sgs.ai_skill_choice.xinghe = function(self, choices)
    local jink, slash = 0, 0
    for _, enemy in ipairs(self.enemies) do
        jink = jink + self:getCardsNum("Jink", enemy)
        slash = slash + self:getCardsNum("Slash", enemy)
    end
    if jink < slash and choices:match("wjqf") then return "wjqf" end
    if choices:match("nmrq") then return "nmrq" end
    return choices:split("+")[1]
end
sgs.ai_skill_choice.lundaoo = function(self, choices)
    if choices:match("leisha") then return "leisha" end
    return choices:split("+")[1]
end

-- 王海宁：征伐优先翻面敌方核心或扩展低防御目标。
sgs.ai_skill_invoke.zhengfa = true
sgs.ai_skill_playerchosen.zhengfa = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end

-- 张小凡：摄魂优先近身敌人，并将弃牌分配给缺牌友方。
sgs.ai_skill_invoke.lundao = function(self)
    return #self.enemies > 0
end
sgs.ai_skill_playerchosen.lundao = function(self, targets)
    return dmxy_friend(self, targets, "handcard")
end

-- 田不易·师恩：把至多三张低价值牌交给缺牌友方，再摸取牌堆顶红牌。
-- 师恩是视图技，必须注册并构造 #shieng 技能卡。
local shieng_skill = {name = "shieng"}
table.insert(sgs.ai_skills, shieng_skill)
shieng_skill.getTurnUseCard = function(self)
    if self.player:hasFlag("shiengused")
        or self.player:isNude()
        or #self.friends_noself == 0 then
        return nil
    end
    return sgs.Card_Parse("#shieng:.:")
end

sgs.ai_skill_use_func["#shieng"] = function(card, use, self)
    local friends = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    local target
    self:sort(friends, "handcard")
    for _, friend in ipairs(friends) do
        if self:isFriend(friend) then
            target = friend
            break
        end
    end
    if not target then return end

    local cards = sgs.QList2Table(self.player:getCards("he"))
    if #cards == 0 then return end
    self:sortByUseValue(cards, true)

    local selected_ids = {}
    for _, candidate in ipairs(cards) do
        if #selected_ids >= 3 then break end
        if not (self.player:getHp() <= 1 and candidate:inherits("Peach")) then
            table.insert(selected_ids, candidate:getEffectiveId())
        end
    end
    if #selected_ids == 0 then return end

    use.card = sgs.Card_Parse("#shieng:" .. table.concat(selected_ids, "+") .. ":")
    use.card:setSkillName("shieng")
    if use.to then use.to:append(target) end
end

-- 田不易·赤焰：将一张杀转化为无视距离和防具的火杀。
-- 赤焰同样是视图技，技能名与卡牌名分别为 chiyan_vs、chiyan_effect。
local chiyan_skill = {name = "chiyan_vs"}
table.insert(sgs.ai_skills, chiyan_skill)
chiyan_skill.getTurnUseCard = function(self)
    if self.player:hasFlag("chiyan_used")
        or self.player:isNude()
        or self:getCardsNum("Slash") == 0 then
        return nil
    end

    for _, player in sgs.qlist(self.room:getOtherPlayers(self.player)) do
        if self:isEnemy(player) and self.player:canSlash(player, false) then
            return sgs.Card_Parse("#chiyan_effect:.:")
        end
    end
end

sgs.ai_skill_use_func["#chiyan_effect"] = function(card, use, self)
    local players = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    self:sort(players, "hp")

    local target
    for _, player in ipairs(players) do
        if self:isEnemy(player) and self.player:canSlash(player, false) then
            target = player
            break
        end
    end
    if not target then return end

    local cards = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(cards, true)

    local slash
    for _, candidate in ipairs(cards) do
        if candidate:inherits("Slash") then
            slash = candidate
            break
        end
    end
    if not slash then return end

    use.card = sgs.Card_Parse("#chiyan_effect:" .. slash:getEffectiveId() .. ":")
    use.card:setSkillName("chiyan_vs")
    if use.to then use.to:append(target) end
end

-- 陆雪琪：神剑御雷优先攻击敌方核心；望月为锁定收益。
sgs.ai_skill_invoke.shenjianyulei = function(self)
    return #self.enemies > 0 and self.player:getHandcardNum() > self.player:getHp()
end
sgs.ai_skill_playerchosen.shenjianyulei = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end

-- 碧瑶：伤心花拿关键牌并逼迫失血；痴情咒支援低手牌友方。
sgs.ai_skill_invoke.shangxinhua = function(self)
    return #self.enemies > 0
end
sgs.ai_skill_playerchosen.shangxinhua = function(self, targets)
    return dmxy_enemy(self, targets, "handcard")
end
sgs.ai_skill_invoke.chiqingzhou = function(self)
    return #self.friends_noself > 0 and self.player:getHp() > 1
end
sgs.ai_skill_playerchosen.chiqingzhou = function(self, targets)
    return dmxy_friend(self, targets, "hp")
end

-- 曾书书：手牌稳定且当前无输出需求时选择延迟摸牌。
sgs.ai_skill_invoke.yuanbo = function(self)
    return self.player:getHandcardNum() >= self.player:getHp()
        and self.player:getHp() > 1
end

-- 神钟会：权优先保留作闪；觉醒后优先拆牌或补伤害。
sgs.ai_skill_invoke.quanshutip = function(self)
    return self.player:getMark("@quanshu") >= 2
end
sgs.ai_skill_choice.luayexin = function(self, choices)
    if self.player:isWounded() and self.player:getMark("@quanshu") >= 3 then
        return "fuckit"
    end
    return choices:match("getcard") and "getcard" or choices:split("+")[1]
end

-- 夏侯恩：剑意索牌优先敌人，代理攻击选择其高风险盟友。
sgs.ai_skill_invoke.jianyi = function(self)
    return #self.enemies > 0
end
sgs.ai_skill_playerchosen.shadetishi = function(self, targets)
    return dmxy_enemy(self, targets, "handcard")
end
sgs.ai_skill_playerchosen.sharentishi = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end
sgs.ai_skill_playerchosen.juedoudetishi = function(self, targets)
    return dmxy_enemy(self, targets, "handcard")
end
sgs.ai_skill_playerchosen.juedoutishi = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end

-- 孔明：判定分支围绕空标记和额外回合收益选择牌或决斗目标。
sgs.ai_skill_choice.zhijii = function(self, choices)
    if self.player:getMark("@kong") >= 7 and choices:match("jue") then return "jue" end
    return choices:match("shun") and "shun" or choices:split("+")[1]
end
sgs.ai_skill_playerchosen.zhijiijue = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end
sgs.ai_skill_playerchosen.zhijiishun = function(self, targets)
    return dmxy_enemy(self, targets, "defense")
end
sgs.ai_skill_playerchosen.zhijiilos = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end

-- 帝血弑天：夜焰目标合计追求击杀或打乱行动顺序，避免低收益自损。
local luayeyan_skill = {name = "Luayeyan"}
table.insert(sgs.ai_skills, luayeyan_skill)
luayeyan_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#LuaYeyanCard")
        or self.player:getHp() <= 2
        or #self.enemies == 0 then
        return nil
    end
    return sgs.Card_Parse("#LuaYeyanCard:.:")
end
sgs.ai_skill_use_func["#LuaYeyanCard"] = function(card, use, self)
    local targets = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    self:sort(targets, "hp")
    local chosen = {}
    for _, player in ipairs(targets) do
        if self:isEnemy(player) then
            table.insert(chosen, player)
            if #chosen >= 2 or self.player:getHp() <= 3 then break end
        end
    end
    if #chosen == 0 then return end
    use.card = card
    if use.to then
        for _, target in ipairs(chosen) do use.to:append(target) end
    end
end
sgs.ai_skill_choice.LuaYeyanCard = function(self, choices)
    return choices:match("bbb") and "bbb" or choices:split("+")[1]
end

-- 补齐其余主动视图技和触发技的 AI 入口。
sgs.ai_skill_invoke.tashe = function(self)
    return #self.enemies > 0
end
sgs.ai_skill_invoke.eatdeath = true
sgs.ai_skill_invoke.baiban = true
sgs.ai_skill_invoke.kaisabo = function(self)
    for _, enemy in ipairs(self.enemies) do
        if not enemy:isNude() then return true end
    end
    return false
end
sgs.ai_skill_invoke.baozou = function(self)
    return #self.enemies > 0
end
sgs.ai_skill_invoke.jianji = function(self)
    if self.player:getPile("jianpile2"):length() >= 3 then return false end
    return self.player:getPhase() ~= sgs.Player_NotActive
        or not self.player:isNude()
end
sgs.ai_skill_invoke.sizhen = function(self)
    return #self.enemies > 0
end
sgs.ai_skill_invoke.nykj = function(self, data)
    local damage = data and data:toDamage()
    return self.player:getHp() > 1 and damage and damage.to
        and self:isEnemy(damage.to)
end
sgs.ai_skill_invoke.miaoyu = function(self)
    return true
end

sgs.ai_skill_use["@@shayi"] = function(self)
    local targets = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    self:sort(targets, "hp")
    local names = {}
    for _, player in ipairs(targets) do
        if self:isEnemy(player) and not player:isAllNude() then
            table.insert(names, player:objectName())
            if #names >= 2 then break end
        end
    end
    if #names == 0 then return "." end
    return "#shayi_card:.:->" .. table.concat(names, "+")
end

local luakuaiyi_skill = {name = "LuaKuaiYi"}
table.insert(sgs.ai_skills, luakuaiyi_skill)
luakuaiyi_skill.getTurnUseCard = function(self)
    if #self.enemies == 0 then return nil end
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if card:isRed() then
            return sgs.Card_Parse("#LuaKuaiYiCard:.:")
        end
    end
end
sgs.ai_skill_use_func["#LuaKuaiYiCard"] = function(card, use, self)
    local candidates = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(candidates, true)
    local subcard
    for _, candidate in ipairs(candidates) do
        if candidate:isRed() then subcard = candidate break end
    end
    if not subcard then return end
    local target = dmxy_enemy(self, self.room:getOtherPlayers(self.player), "handcard2")
    if not target or target:isKongcheng()
        or target:hasFlag("LuaKuaiYiTarget") then return end
    use.card = sgs.Card_Parse("#LuaKuaiYiCard:" .. subcard:getEffectiveId() .. ":")
    use.card:setSkillName("LuaKuaiYi")
    if use.to then use.to:append(target) end
end

local chsjuehun_skill = {name = "ChsJuehun"}
table.insert(sgs.ai_skills, chsjuehun_skill)
chsjuehun_skill.getTurnUseCard = function(self)
    if self.player:getMark("@huixuan") <= 0 or #self.enemies == 0 then return nil end
    return sgs.Card_Parse("#ChsJuehunCard:.:")
end
sgs.ai_skill_use_func["#ChsJuehunCard"] = function(card, use, self)
    local target = dmxy_enemy(self, self.room:getOtherPlayers(self.player), "hp")
    if not target then return end
    use.card = card
    if use.to then use.to:append(target) end
end

local function add_dmxy_pile_view_skill(skill_name, card_name, pile_name)
    local skill = {name = skill_name}
    table.insert(sgs.ai_skills, skill)
    skill.getTurnUseCard = function(self)
        if self.player:getPile(pile_name):isEmpty() or self.player:isNude() then return nil end
        return sgs.Card_Parse("#" .. card_name .. ":.:")
    end
    sgs.ai_skill_use_func["#" .. card_name] = function(card, use, self)
        local cards = sgs.QList2Table(self.player:getCards("he"))
        if #cards == 0 then return end
        self:sortByUseValue(cards, true)
        use.card = sgs.Card_Parse(
            "#" .. card_name .. ":" .. cards[1]:getEffectiveId() .. ":"
        )
        use.card:setSkillName(skill_name)
    end
end
add_dmxy_pile_view_skill("cuozhe", "cuozhecard", "zhi2")
add_dmxy_pile_view_skill("bodong", "bodongCard", "keyin")

local celou_skill = {name = "celou"}
table.insert(sgs.ai_skills, celou_skill)
celou_skill.getTurnUseCard = function(self)
    if self.player:hasFlag("clused") or self.player:getHp() <= 1 or #self.enemies == 0 then
        return nil
    end
    for _, enemy in ipairs(self.enemies) do
        if self.player:inMyAttackRange(enemy) then return sgs.Card_Parse("#celoucard:.:") end
    end
end
sgs.ai_skill_use_func["#celoucard"] = function(card, use, self)
    local targets = {}
    for _, enemy in ipairs(self.enemies) do
        if self.player:inMyAttackRange(enemy) then table.insert(targets, enemy) end
    end
    if #targets == 0 then return end
    self:sort(targets, "hp")
    use.card = card
    if use.to then use.to:append(targets[1]) end
end

local function make_dmxy_two_color_skill(skill_name, card_name, want_red)
    local skill = {name = skill_name}
    table.insert(sgs.ai_skills, skill)
    skill.getTurnUseCard = function(self)
        local cards = sgs.QList2Table(self.player:getCards("he"))
        self:sortByUseValue(cards, true)
        local ids = {}
        for _, card in ipairs(cards) do
            if (want_red and card:isRed()) or ((not want_red) and card:isBlack()) then
                table.insert(ids, card:getEffectiveId())
                if #ids == 2 then break end
            end
        end
        if #ids < 2 then return nil end

        for _, enemy in ipairs(self.enemies) do
            if not enemy:isAllNude() then
                local card = sgs.Sanguosha:cloneCard(card_name, sgs.Card_NoSuit, 0)
                card:addSubcard(ids[1])
                card:addSubcard(ids[2])
                card:setSkillName(skill_name)
                return card
            end
        end
    end
end
make_dmxy_two_color_skill("yisenone", "snatch", true)
make_dmxy_two_color_skill("yisentwo", "dismantlement", false)

local bangzhu_skill = {name = "bangzhu_vs"}
table.insert(sgs.ai_skills, bangzhu_skill)
bangzhu_skill.getTurnUseCard = function(self)
    if self.player:hasFlag("bangzhu_used") or self.player:isNude()
        or #self.friends_noself == 0 then
        return nil
    end
    return sgs.Card_Parse("#bangzhu_effect:.:")
end
sgs.ai_skill_use_func["#bangzhu_effect"] = function(card, use, self)
    local target = dmxy_friend(self, self.room:getOtherPlayers(self.player), "handcard")
    if not target then return end
    local cards = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(cards, true)
    local ids = {}
    for _, candidate in ipairs(cards) do
        table.insert(ids, candidate:getEffectiveId())
        if #ids >= 2 then break end
    end
    if #ids == 0 then return end
    use.card = sgs.Card_Parse("#bangzhu_effect:" .. table.concat(ids, "+") .. ":")
    use.card:setSkillName("bangzhu_vs")
    if use.to then use.to:append(target) end
end

local lundaoo_skill = {name = "lundaoo"}
table.insert(sgs.ai_skills, lundaoo_skill)
lundaoo_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#lundaoo_card") or self.player:isNude()
        or #self.enemies == 0 then
        return nil
    end
    return sgs.Card_Parse("#lundaoo_card:.:")
end
sgs.ai_skill_use_func["#lundaoo_card"] = function(card, use, self)
    local cards = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(cards, true)
    local subcard = cards[1]
    if not subcard then return end

    local target
    if subcard:getSuit() == sgs.Card_Heart then
        target = dmxy_friend(self, self.room:getOtherPlayers(self.player), "hp")
    else
        target = dmxy_enemy(self, self.room:getOtherPlayers(self.player), "hp")
    end
    if not target then return end
    use.card = sgs.Card_Parse("#lundaoo_card:" .. subcard:getEffectiveId() .. ":")
    use.card:setSkillName("lundaoo")
    if use.to then use.to:append(target) end
end
sgs.ai_skill_playerchosen.slashtarget = function(self, targets)
    return dmxy_enemy(self, targets, "hp")
end
sgs.ai_skill_playerchosen.choosetarget = function(self, targets)
    return dmxy_enemy(self, targets, "handcard2")
end

local thkunyi_skill = {name = "thkunyi"}
table.insert(sgs.ai_skills, thkunyi_skill)
thkunyi_skill.getTurnUseCard = function(self)
    if self.player:getMark("@kunyi") <= 0 or #self.enemies == 0 then return nil end
    return sgs.Card_Parse("#thkunyicard:.:")
end
sgs.ai_skill_use_func["#thkunyicard"] = function(card, use, self)
    use.card = card
end

local function chiqingzhou_target(self)
    local targets = {}
    for _, player in sgs.qlist(self.room:getOtherPlayers(self.player)) do
        if self.player:inMyAttackRange(player) and self:isFriend(player) then
            table.insert(targets, player)
        end
    end
    if #targets == 0 then return nil end
    self:sort(targets, "hp")
    return targets[1]
end

local chiqingzhou_skill = {name = "chiqingzhou"}
table.insert(sgs.ai_skills, chiqingzhou_skill)
chiqingzhou_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#chiqingzhoucard") or not self.player:faceUp() then return nil end
    local target = chiqingzhou_target(self)
    if not target then return nil end
    return sgs.Card_Parse("#chiqingzhoucard:.:")
end
sgs.ai_skill_use_func["#chiqingzhoucard"] = function(card, use, self)
    local target = chiqingzhou_target(self)
    if not target then return end
    use.card = card
    if use.to then use.to:append(target) end
end

local dnfjingtong_skill = {name = "dnfjingtong"}
table.insert(sgs.ai_skills, dnfjingtong_skill)
dnfjingtong_skill.getTurnUseCard = function(self)
    local weapon = self.player:getWeapon()
    if not weapon or weapon:getRange() ~= 1 or not self.player:canSlashWithoutCrossbow() then
        return nil
    end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, candidate in ipairs(cards) do
        if candidate:isRed() then
            local slash = sgs.Sanguosha:cloneCard("slash", candidate:getSuit(), candidate:getNumber())
            slash:addSubcard(candidate)
            slash:setSkillName("dnfjingtong")
            return slash
        end
    end
end

-- 剑魂·疾影手：手中有实体【杀】时，按剑冢武器攻击距离从高到低主动取出一把。
local function jianhun_hand_slash(player)
    for _, card in sgs.qlist(player:getHandcards()) do
        if card:inherits("Slash") then return card end
    end
    return nil
end

-- 剑冢里的牌是 Card 基类对象，不能调用 Weapon::getRange()；
-- 与通用 AI 一致，通过类名查询引擎登记的武器攻击范围。
local function jianhun_weapon_range(card)
    if not card then return 0 end
    return sgs.weapon_range[card:className()] or 0
end

local function jianhun_best_pile_weapons(player)
    local best_weapons = {}
    local best_range = -1
    for _, card_id in sgs.qlist(player:getPile("jianpile2")) do
        local card = sgs.Sanguosha:getCard(card_id)
        if card and card:inherits("Weapon") then
            local range = jianhun_weapon_range(card)
            if range > best_range then
                best_range = range
                best_weapons = {card}
            elseif range == best_range then
                table.insert(best_weapons, card)
            end
        end
    end
    return best_weapons
end

local function jianhun_can_reach_enemy(self, weapon, slash)
    local weapon_range = jianhun_weapon_range(weapon)
    for _, enemy in ipairs(self.enemies) do
        if enemy:isAlive() and enemy:objectName() ~= self.player:objectName() then
            -- distanceTo 已计入己方-1马、敌方+1马和距离类技能；
            -- 这里等价于 canSlash 的距离及目标合法性检查，但使用候选武器代替当前武器。
            if self.player:distanceTo(enemy) <= weapon_range
                and not (enemy:hasSkill("kongcheng") and enemy:isKongcheng())
                and not self.room:isProhibited(self.player, enemy, slash) then
                return true
            end
        end
    end
    return false
end

local function jianhun_should_take_weapon(self)
    -- 限制只在 AI 层执行：每名剑魂每个出牌阶段至多主动使用一次疾影手。
    if self.player:hasUsed("#jianji_card") then return false end
    local slash = jianhun_hand_slash(self.player)
    if not slash then return false end
    local weapons = jianhun_best_pile_weapons(self.player)
    if #weapons == 0 then return false end
    -- 最高范围候选仍无法覆盖任何敌人时不取武器。
    return jianhun_can_reach_enemy(self, weapons[1], slash)
end

local jianhun_jianji_skill = {name = "jianji"}
table.insert(sgs.ai_skills, jianhun_jianji_skill)
jianhun_jianji_skill.getTurnUseCard = function(self)
    if not jianhun_should_take_weapon(self) then return nil end
    return sgs.Card_Parse("#jianji_card:.:")
end
sgs.ai_skill_use_func["#jianji_card"] = function(card, use, self)
    use.card = card
end
sgs.ai_skill_askforag.jianji_card = function(self, card_ids)
    local best_weapons = {}
    local best_range = -1
    for _, card_id in ipairs(card_ids) do
        local card = sgs.Sanguosha:getCard(card_id)
        if card and card:inherits("Weapon") then
            local range = jianhun_weapon_range(card)
            if range > best_range then
                best_range = range
                best_weapons = {card}
            elseif range == best_range then
                table.insert(best_weapons, card)
            end
        end
    end
    if #best_weapons == 0 then return -1 end
    local chosen = best_weapons[math.random(1, #best_weapons)]
    self.jianhun_pending_weapon_id = chosen:getEffectiveId()
    return self.jianhun_pending_weapon_id
end

-- 疾影手技能卡本身没有优先级项，提高它以确保先取武器、再使用【杀】。
local old_get_use_priority = SmartAI.getUsePriority
function SmartAI:getUsePriority(card)
    if card and card:objectName() == "jianji_card"
        and self.player:hasSkill("jianji")
        and jianhun_should_take_weapon(self) then
        return 9.5
    end
    return old_get_use_priority(self, card)
end

-- 通用装备策略可能因手牌数或装备评分不装备新取出的武器；只对本次取出的牌强制装备。
local old_use_equip_card_for_jianhun = SmartAI.useEquipCard
function SmartAI:useEquipCard(card, use)
    local pending_id = self.jianhun_pending_weapon_id
    if pending_id and self.player:hasSkill("jianji")
        and card:getEffectiveId() == pending_id then
        use.card = card
        if not use.isDummy then self.jianhun_pending_weapon_id = nil end
        return
    end
    return old_use_equip_card_for_jianhun(self, card, use)
end

-- 无名：天剑为全局被动反制，无独立发动或目标选择，通用 AI 足够。

-- 武将策略索引：
-- 令东来：保护自身，转移高价值攻击，复制主动进攻技能。
-- 社长：低价值红牌发动烈风拳，凯撒波拆敌方核心牌，濒死时再变身。
-- Ω社长：多目标血腥屠戮，天国之门用于高牌差和可承受失血局面。
-- 八神庵：火杀压血，鬼步保命，八酒杯翻面高威胁敌人。
-- 暴走八神：八稚女优先处决无救援的敌方核心。
-- 阿修罗：维持意志和刻印，杀意拆关键牌，接近五标记时推动觉醒。
-- 剑魂：按距离和防具调度剑冢武器，觉醒后保护幻影剑舞组合。
-- 狂战士：有自救资源时以生命换伤害，死亡抗拒后继续进攻。
-- 帝血弑天：夜焰组合目标追求击杀或打乱行动顺序。
-- 鬼泣：四阵按回血、拆牌、翻面和斩杀需求选择。
-- 冯强：怒意狂击用于补刀，暴走加伤只在可命中时使用。
-- 陈昊：交换目标优先敌方核心牌和缺牌友方。
-- 林宜森：红牌对偷关键牌，黑牌对拆装备与判定牌。
-- 卢威：喵眼转交关键牌，不知火补刀穿透距离。
-- 张彦君：向缺牌友方赠送冗余牌并争取回赠。
-- 王海峰：星河按敌方闪杀比例选 AOE，论道按花色最大化收益。
-- 王海宁：征伐优先翻面核心或扩展低防御目标。
-- 张小凡：摄魂拆近身敌人并把获得牌分配给缺牌友方。
-- 田不易：师恩支援友方换红牌，赤焰打击高防具目标。
-- 陆雪琪：望月稳定过牌，神剑御雷攻击敌方核心。
-- 碧瑶：伤心花拿关键牌并迫使失血，痴情咒支援低手牌友方。
-- 曾书书：安全且无需即时摸牌时使用渊博延迟收益。
-- 流氓表：退守按防御缺口发动，养政向缺牌友方分配多余牌。
-- 神钟会：权优先留作闪，三权后觉醒并继续获取核心牌。
-- 夏侯恩：优先青釭剑，剑意索牌和代理攻击围绕敌方响应能力。
-- 界·关羽：寻找有牌敌人拼点，敌空手时不发动，必要时支援友方回血。
-- 孔明：围绕判定结果选择偷牌、决斗、空标记和额外回合。
-- 无名：全局被动反制，无独立按钮，保持通用策略。

