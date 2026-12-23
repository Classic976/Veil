-- VEIL v1.5 SOLO TEST MODE + CORE
-- 1-8 PLAYER SUPPORT

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local event = ReplicatedStorage:FindFirstChild("VEIL_Event")

if not event then
	event = Instance.new("RemoteEvent")
	event.Name = "VEIL_Event"
	event.Parent = ReplicatedStorage
end

local CONFIG = {
	MIN_PLAYERS = 1, -- Solo testing enabled
	MAX_PLAYERS = 8,
	SOLO_TEST_MODE = true,

	LOBBY_TIME = 20,
	NIGHT_TIME = 20,
	DISCUSSION_TIME = 30,
	VOTING_TIME = 15,
}

local state = {
	running = false,
	phase = "Lobby",
	roundId = 0,

	participants = {},
	alive = {},
	roles = {},

	nightActions = {},
	votes = {},
	protectedTarget = nil,
}

local function broadcast(action, data)
	event:FireAllClients(action, data)
end

local function message(player, action, data)
	event:FireClient(player, action, data)
end

local function getParticipants()
	local result = {}

	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("VEIL_Ready") == true then
			table.insert(result, player)
		end
	end

	return result
end

local function getAlive()
	local result = {}

	for _, player in ipairs(state.participants) do
		if player.Parent == Players
			and state.alive[player] == true then

			table.insert(result, player)
		end
	end

	return result
end

local function isAlive(player)
	return state.alive[player] == true
end

local function setPhase(phase)
	state.phase = phase

	broadcast("Phase", phase)
end

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = math.random(i)

		list[i], list[j] = list[j], list[i]
	end
end

local function teleportToSpawn(player, spawnName)
	local spawnPart = workspace:FindFirstChild(spawnName, true)

	if not spawnPart or not spawnPart:IsA("BasePart") then
		return
	end

	local character = player.Character

	if character then
		character:PivotTo(spawnPart.CFrame + Vector3.new(0, 3, 0))
	end
end

local function eliminate(player, reason)
	if not isAlive(player) then
		return
	end

	state.alive[player] = false
	player:SetAttribute("VEIL_Alive", false)

	message(player, "Eliminated", reason or "You have been eliminated")

	broadcast("PlayerEliminated", {
		Player = player.Name,
		Reason = reason or "Eliminated",
	})

	teleportToSpawn(player, "VEIL_SpectatorSpawn")
end

local function checkWinner()
	-- In solo test mode, do not trigger real faction win conditions.
	if CONFIG.SOLO_TEST_MODE and #state.participants == 1 then
		return nil
	end

	local alive = getAlive()

	local distorterAlive = false
	local normalAlive = 0

	for _, player in ipairs(alive) do
		if state.roles[player] == "Distorter" then
			distorterAlive = true
		else
			normalAlive += 1
		end
	end

	if not distorterAlive then
		return "Players"
	end

	if normalAlive <= 1 then
		return "Distorter"
	end

	return nil
end

local function finishRound(winner)
	if not state.running then
		return
	end

	state.running = false
	setPhase("Ended")

	broadcast("RoundResult", winner)

	for _, player in ipairs(state.participants) do
		if player.Parent == Players then
			message(player, "RoundResult", winner)

			player:SetAttribute("VEIL_Alive", false)
			player:SetAttribute("VEIL_Role", nil)
			player:SetAttribute("VEIL_Ready", false)

			teleportToSpawn(player, "VEIL_LobbySpawn")
		end
	end

	task.wait(5)

	state.participants = {}
	state.alive = {}
	state.roles = {}
	state.votes = {}
	state.nightActions = {}
	state.protectedTarget = nil

	setPhase("Lobby")
end

local function assignRoles(playersList)
	shuffle(playersList)

	local rolePool = {
		"Observer",
		"Archivist",
		"Guardian",
		"Analyst",
		"Judge",
		"Observer",
		"Archivist",
	}

	state.roles = {}
	state.alive = {}

	for i, player in ipairs(playersList) do
		state.alive[player] = true

		if CONFIG.SOLO_TEST_MODE and #playersList == 1 then
			state.roles[player] = "Observer" -- safe role for solo UI/phase testing
		elseif i == 1 then
			state.roles[player] = "Distorter"
		else
			state.roles[player] = rolePool[i - 1]
				or "Observer"
		end

		player:SetAttribute("VEIL_Alive", true)
		player:SetAttribute("VEIL_Role", state.roles[player])

		message(player, "Role", state.roles[player])
	end
end

local function openNight()
	state.nightActions = {}
	state.protectedTarget = nil

	setPhase("Night")

	for _, player in ipairs(getAlive()) do
		message(player, "NightOpen", state.roles[player])
	end

	task.wait(CONFIG.NIGHT_TIME)

	if not state.running then
		return
	end

	resolveNight()
end

function resolveNight()
	local target = state.nightActions.Distorter
	local protected = state.nightActions.Guardian
	local investigator = state.nightActions.Analyst

	local eliminatedTarget = nil

	if target and isAlive(target) then
		if target == protected then
			broadcast("NightResult", "Someone was protected")
		else
			eliminatedTarget = target
			eliminate(target, "Night elimination")
		end
	end

	if investigator and isAlive(investigator) then
		local inspectTarget = state.nightActions.AnalystTarget

		if inspectTarget and isAlive(inspectTarget) then
			local role = state.roles[inspectTarget]

			message(
				investigator,
				"AbilityResult",
				"Investigation: " .. inspectTarget.Name
					.. " is "
					.. tostring(role)
			)
		end
	end

	for _, player in ipairs(state.participants) do
		if player.Parent == Players then
			message(player, "NightClose")
		end
	end

	local winner = checkWinner()

	if winner then
		finishRound(winner)
		return
	end

	openDiscussion()
end

function openDiscussion()
	setPhase("Discussion")

	broadcast("DiscussionOpen", CONFIG.DISCUSSION_TIME)

	task.wait(CONFIG.DISCUSSION_TIME)

	if state.running then
		openVoting()
	end
end

function openVoting()
	state.votes = {}

	setPhase("Voting")

	broadcast("VotingOpen", CONFIG.VOTING_TIME)

	task.wait(CONFIG.VOTING_TIME)

	if not state.running then
		return
	end

	resolveVoting()
end

function resolveVoting()
	local counts = {}
	local totalVotes = 0

	for voter, target in pairs(state.votes) do
		if isAlive(voter)
			and target
			and isAlive(target) then

			counts[target] = (counts[target] or 0) + 1
			totalVotes += 1
		end
	end

	local highest = 0
	local winner = nil
	local tied = false

	for target, count in pairs(counts) do
		if count > highest then
			highest = count
			winner = target
			tied = false
		elseif count == highest then
			tied = true
		end
	end

	if winner and not tied and highest > 0 then
		eliminate(winner, "Voting")

		broadcast("VoteResult", {
			Target = winner.Name,
			Votes = highest,
		})
	else
		broadcast("VoteResult", "No elimination")
	end

	local roundWinner = checkWinner()

	if roundWinner then
		finishRound(roundWinner)
		return
	end

	-- Solo test completes after one full phase cycle so UI can be inspected.
	if CONFIG.SOLO_TEST_MODE and #state.participants == 1 then
		finishRound("Solo Test Completed")
		return
	end

	openNight()
end

event.OnServerEvent:Connect(function(player, action, data)

	if action == "Ready" then
		if state.running then
			return
		end

		player:SetAttribute("VEIL_Ready", data == true)

		broadcast("ReadyUpdate", {
			Player = player.Name,
			Ready = data == true,
		})

		return
	end

	if not state.running then
		return
	end

	if not isAlive(player) then
		return
	end

	if action == "NightAction" then
		if state.phase ~= "Night" then
			return
		end

		if typeof(data) ~= "number" then
			return
		end

		local target = Players:GetPlayerByUserId(data)

		if not target
			or target == player
			or not isAlive(target) then
			return
		end

		local role = state.roles[player]

		if role == "Distorter" then
			if state.nightActions.Distorter then
				return
			end

			state.nightActions.Distorter = target

			message(player, "AbilityResult", "Target selected")

		elseif role == "Guardian" then
			if state.nightActions.Guardian then
				return
			end

			state.nightActions.Guardian = target

			message(player, "AbilityResult", "Protection selected")

		elseif role == "Analyst" then
			if state.nightActions.Analyst then
				return
			end

			state.nightActions.Analyst = player
			state.nightActions.AnalystTarget = target

			message(player, "AbilityResult", "Investigation submitted")
		end

		return
	end

	if action == "Vote" then
		if state.phase ~= "Voting" then
			return
		end

		if typeof(data) ~= "number" then
			return
		end

		local target = Players:GetPlayerByUserId(data)

		if not target or not isAlive(target) then
			return
		end

		if state.votes[player] then
			return
		end

		state.votes[player] = target

		message(player, "VoteSubmitted", "Vote submitted")
	end
end)

local function startRound(playersList)
	if state.running then
		return
	end

	if #playersList < CONFIG.MIN_PLAYERS then
		return
	end

	state.running = true
	state.roundId += 1

	state.participants = playersList

	assignRoles(playersList)

	setPhase("Starting")

	for _, player in ipairs(playersList) do
		teleportToSpawn(player, "VEIL_GameSpawn")
	end

	task.wait(3)

	openNight()
end

Players.PlayerAdded:Connect(function(player)
	player:SetAttribute("VEIL_Ready", false)
	player:SetAttribute("VEIL_Alive", false)
end)

Players.PlayerRemoving:Connect(function(player)
	state.alive[player] = nil
	state.roles[player] = nil
	state.votes[player] = nil
	state.nightActions[player] = nil

	for voter, target in pairs(state.votes) do
		if target == player then
			state.votes[voter] = nil
		end
	end

	if state.running then
		local winner = checkWinner()

		if winner then
			finishRound(winner)
		end
	end
end)

task.spawn(function()
	while true do
		task.wait(2)

		if not state.running then
			local ready = getParticipants()

			if #ready >= CONFIG.MIN_PLAYERS then
				setPhase("Countdown")

				for i = CONFIG.LOBBY_TIME, 1, -1 do
					if state.running then
						break
					end

					local current = getParticipants()

					if #current < CONFIG.MIN_PLAYERS then
						setPhase("Lobby")
						break
					end

					broadcast("Countdown", i)

					task.wait(1)
				end

				local finalPlayers = getParticipants()

				if #finalPlayers >= CONFIG.MIN_PLAYERS
					and not state.running then

					startRound(finalPlayers)
				end
			else
				setPhase("Lobby")
			end
		end
	end
end)

print("[VEIL] v1.5 SOLO TEST MODE + CORE LOADED")
