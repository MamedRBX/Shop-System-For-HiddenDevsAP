--[[
	Hey there!
	this is my code for the application as a Luau scripter.

	This is a rotating shop system that has titles | emotes | crates and other stuff to buy with either Robux or currency, in this case FeatherCoins.
	This is from my game "Chicken Games", which is not out yet, so you might see a few chickens.
	I reduced the timers for the shop rerolls, it is usually 4 hours for the titles and 12 hours for the emotes.
	Timers are global and based on 06:00 UTC time as a reference.
	It is slightly comment heavy to explain some unclear functions which are not self explanatory.

	Most functions are extracted from other modules, but for the sake of presentation I put them inside this file. Also, the emote and title shop logic was separated into module scripts originally, but I merged them since it is part of one whole Shop System and I can only submit one script.
	Other subsystems are not explicitly shown, since that would explode the line count.
	
	[Important]: The timer could be off by seconds by ping , since the real timers are much longer i didnt bother. But it is noticeable with those short reroll times.
]]


--// Services
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

--// Folders
local Server = ServerScriptService
local Config = ReplicatedStorage.Config

--// Modules
local ProfileManager = require(Server.PlayerData.ProfileManager)
local RarityConfig = require(Config.Rarity)
local TitleConfig = require(Config.TitelsConfig.TitleConfig)
local EmoteConfig = require(Config.EmotesConfig.EmotesConfig)
local RemoteMapping = require(ReplicatedStorage.Remotes.RemoteMapper)
local Currency = require(Server.Systems.CurrencySystem.CurrencyServer)
local TitleServer = require(Server.Systems.Titels.TitleServer)
local EmoteSystem = require(Server.Systems.EmoteSystem.EmoteSystem)
local EmoteCrateSystem = require(Server.Systems.EmoteSystem.EmoteCreates)

--start
local ShopSystem = {}


--constants
local TITLE_CYCLE_SECONDS = 20
local EMOTE_CYCLE_SECONDS = 60
local ANCHOR_OFFSET = 6 * 60 * 60


--// Helper Functions //----

local function getCurrentCycle(cycleSeconds: number): number
	return math.floor((os.time() - ANCHOR_OFFSET) / cycleSeconds)
end

local function getTitleShopData(player: Player)
	local profile = ProfileManager.profiles[player]
	if not profile then
		return nil, nil
	end
	return profile, profile.Data.Shop.TitleShop
end

local function getEmoteShopData(player: Player)
	local profile = ProfileManager.profiles[player]
	if not profile then
		return nil, nil
	end
	return profile, profile.Data.Shop.EmoteShop
end

local function sendTitleShop(player: Player)
	local profile, titleShop = getTitleShopData(player)
	if not profile or not titleShop then
		return
	end
	RemoteMapping.Titles.updateCurrentTitleShop:FireClient(player, titleShop)
end

local function sendEmoteShop(player: Player)
	local profile, emoteShop = getEmoteShopData(player)
	if not profile or not emoteShop then
		return
	end
	RemoteMapping.Emotes.updateCurrentEmoteShop:FireClient(player, emoteShop)
end

--// Action functions //----

-- client makes a request for the title and emote shop once they load in , to either update their current shop or to use the current one based on the currentCycle
local function buildTitleShop(player: Player)
	local profile, titleShop = getTitleShopData(player)
	if not profile or not titleShop then
		return
	end

	titleShop.currentCycle = getCurrentCycle(TITLE_CYCLE_SECONDS)
	titleShop.CurrencyTitleCrates = 5

	local selectedRarities = RarityConfig.Roll3RaritesForTitleShop()
	if not selectedRarities then
		return warn("Missing selected rarities")
	end

	local selectedTitles = {}

	for i = 1, 3 do
		local rarity = selectedRarities[i]
		local obtainedRarities = TitleConfig.GetTitlesFromDataWithRarity(profile.Data.Titles, rarity)

		local titleId = TitleConfig.GetRandomCreateTitleByRarity(rarity, obtainedRarities)
		table.insert(selectedTitles, titleId)
	end

	table.sort(selectedTitles, function(a: string, b: string)
		local aConfig = TitleConfig.GetTitel(a)
		local bConfig = TitleConfig.GetTitel(b)

		if not aConfig or not bConfig then
			return false
		end

		return RarityConfig.getRarityLayoutOrder(aConfig.Rarity)
			< RarityConfig.getRarityLayoutOrder(bConfig.Rarity)
	end)

	titleShop.Titles = selectedTitles
	sendTitleShop(player)
end

local function buildEmoteShop(player: Player)
	local profile, emoteShop = getEmoteShopData(player)
	if not profile or not emoteShop then
		return
	end

	emoteShop.currentCycle = getCurrentCycle(EMOTE_CYCLE_SECONDS)
	emoteShop.CurrencyEmoteCrates = 1

	local selectedRarites = RarityConfig.Roll2RaritesForEmoteShop()
	if not selectedRarites then
		return warn("Missing selected rarites")
	end

	local selectedEmotes = {}
	local currentHighestOrder = 0

	for i = 1, 2 do
		local rarity = selectedRarites[i]
		local obtainedRarites = EmoteConfig.GetEmotesFromDataWithRarity(profile.Data.Emotes, rarity)
		local orderNumber = RarityConfig.getRarityLayoutOrder(rarity)

		if orderNumber < currentHighestOrder then
			table.insert(selectedEmotes, 1, EmoteConfig.GetRandomCreateEmoteByRarity(rarity, obtainedRarites))
			currentHighestOrder = orderNumber
		else
			table.insert(selectedEmotes, EmoteConfig.GetRandomCreateEmoteByRarity(rarity, obtainedRarites))
		end
	end

	emoteShop.Emotes = selectedEmotes
	sendEmoteShop(player)
end





--its a check if the player needs a new shop based on the currentCycle, if its deprecated , we update
local function titleShopNeedsReset(player: Player): boolean
	local profile, titleShop = getTitleShopData(player)
	if not profile or not titleShop then
		return false
	end

	if getCurrentCycle(TITLE_CYCLE_SECONDS) ~= titleShop.currentCycle then
		return true
	end

	for _, titleId: string in titleShop.Titles do
		local titleConfig = TitleConfig.GetTitel(titleId)
		if not titleConfig then
			return true
		end
	end

	return false
end

local function emoteShopNeedsReset(player: Player): boolean
	local profile, emoteShop = getEmoteShopData(player)
	if not profile or not emoteShop then
		return false
	end

	if getCurrentCycle(EMOTE_CYCLE_SECONDS) ~= emoteShop.currentCycle then
		return true
	end

	for _, emoteId: string in emoteShop.Emotes do
		local emoteConfig = EmoteConfig.GetEmote(emoteId)
		if not emoteConfig then
			return true
		end
	end

	return false
end

-- this checks if a shop cycle changed ,update/1sec would usually be update/5sec 
local function startShopCycleObserver()
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in game.Players:GetPlayers() do
				local profile = ProfileManager.profiles[player]
				if profile then
					if titleShopNeedsReset(player) then
						buildTitleShop(player)
					end

					if emoteShopNeedsReset(player) then
						buildEmoteShop(player)
					end
				end
			end
		end
	end)
end

--we call these two functions right when the client sends the request 
local function onGrabTitleShop(player: Player)
	local profile, titleShop = getTitleShopData(player)
	if not profile or not titleShop then
		return
	end

	if titleShopNeedsReset(player) then
		buildTitleShop(player)
	else
		sendTitleShop(player)
	end
end

local function onGrabEmoteShop(player: Player)
	local profile, emoteShop = getEmoteShopData(player)
	if not profile or not emoteShop then
		return
	end

	if emoteShopNeedsReset(player) then
		buildEmoteShop(player)
	else
		sendEmoteShop(player)
	end
end

--its slightly obvious , we check if the player has enough money , if he has the user has the title in his shop , if he already owns it , and if that title even exits
--after all that we subract his coins and give him the title , same with the emotes
local function onBuyTitle(player: Player, titleId: string)
	local profile, titleShop = getTitleShopData(player)
	if not profile or not titleShop then
		return
	end


	if profile.Data.Titles[titleId] then
		return warn("Player already has that title")
	end

	local titleConfig = TitleConfig.GetTitel(titleId)
	if not titleConfig then
		return
	end

	local validShopTitle = false
	for i = 1, 3 do
		if titleShop.Titles[i] == titleId then
			validShopTitle = true
			break
		end
	end

	if not validShopTitle then
		return warn("player does not have title:",titleId ,  " in shop to buy, shop: ", titleShop.Titles)
	end

	local titleCost = RarityConfig.getTitleCost(titleConfig.Rarity)
	if not titleCost then
		return
	end

	if profile.Data.FeatherCoins < titleCost then
		return warn("player: ", player.Name, " dosent have enough feather to buy title: ", titleId)
	end

	Currency.AddFeatherCoins(player, -titleCost)
	TitleServer.addTitle(titleId, player)
	RemoteMapping.Titles.buyTitle:FireClient(player, titleId)
end

local function onBuyEmote(player: Player, emoteId: string)
	local profile, emoteShop = getEmoteShopData(player)
	if not profile or not emoteShop then
		return
	end

	if profile.Data.Emotes[emoteId] then
		return warn("Player already owns this emote in his data")
	end

	local validEmoteToBuy = false
	for _, contextEmoteId: string in emoteShop.Emotes do
		if contextEmoteId == emoteId then
			validEmoteToBuy = true
			break
		end
	end

	if not validEmoteToBuy then
		return
	end

	local emoteConfig = EmoteConfig.GetEmote(emoteId)
	if not emoteConfig then
		return
	end

	local emoteCost = RarityConfig.emoteCosts[emoteConfig.Rarity]
	if not emoteCost then
		return
	end

	if profile.Data.FeatherCoins < emoteCost then
		return warn(
			"Player does not have enough feather coins to purchase emote: ",
			emoteConfig.Name,
			", player: ",
			player.Name,
			" is missing ",
			emoteCost - profile.Data.FeatherCoins,
			" featherCoins"
		)
	end

	Currency.AddFeatherCoins(player, -emoteCost)
	EmoteSystem.OnGiveEmote(player, emoteId)
end

--here we do a slightly differant check , we check if the crates in the users shop are in stock , they refill each reroll 
local function onBuyTitleCrate(player: Player)
	local profile, titleShop = getTitleShopData(player)
	if not profile or not titleShop then
		return
	end

	if titleShop.CurrencyTitleCrates < 1 then
		return warn("Player: ", player.Name, " has no crates left on stock in his shop: ", titleShop)
	end

	if profile.Data.FeatherCoins < 1000 then
		return warn("Player cant affort TitleCrate , missing: ", tostring(1000 - profile.Data.FeatherCoins))
	end

	titleShop.CurrencyTitleCrates -= 1
	Currency.AddFeatherCoins(player, -1000)
	TitleServer.addTitleCreate(player, 1, 1)

	RemoteMapping.Titles.buyTitleCrate:FireClient(player, titleShop.CurrencyTitleCrates)
end

local function onBuyEmoteCrate(player: Player)
	local profile, emoteShop = getEmoteShopData(player)
	if not profile or not emoteShop then
		return
	end

	if emoteShop.CurrencyEmoteCrates < 1 then
		return warn("no more emote crates for player: ", player.Name, " left to buy in shop: ", emoteShop)
	end

	if profile.Data.FeatherCoins < EmoteConfig.EmoteCreateCost then
		return warn("User: ", player.Name, "does not have enough feathers to buy emote create")
	end

	emoteShop.CurrencyEmoteCrates -= 1
	Currency.AddFeatherCoins(player, -EmoteConfig.EmoteCreateCost)
	EmoteCrateSystem.addEmoteCreate(player, 1, 1)

	RemoteMapping.Emotes.buyEmoteCreate:FireClient(player, emoteShop.CurrencyEmoteCrates)
end



--// Signals //----
RemoteMapping.Titles.grabCurrentTitleShop.OnServerEvent:Connect(onGrabTitleShop)
RemoteMapping.Titles.buyTitle.OnServerEvent:Connect(onBuyTitle)
RemoteMapping.Titles.buyTitleCrate.OnServerEvent:Connect(onBuyTitleCrate)

RemoteMapping.Emotes.getCurrentEmoteShop.OnServerEvent:Connect(onGrabEmoteShop)
RemoteMapping.Emotes.buyEmote.OnServerEvent:Connect(onBuyEmote)
RemoteMapping.Emotes.buyEmoteCreate.OnServerEvent:Connect(onBuyEmoteCrate)



function ShopSystem.Init() 
	startShopCycleObserver()
	
end

return ShopSystem
