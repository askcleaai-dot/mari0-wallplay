function love.conf(t)
	t.author = "Maurice"
	t.identity = "mari0"
	t.console = false
	--t.screen = false
	t.modules.physics = false
	t.version = "11.5"
	t.window.title = "Mari0"
	if os.getenv("WALLPLAY_URL") then
		-- WallPlay capture la fenêtre : sans bordure, redimensionnée à la taille du projecteur à l'arrivée du niveau
		t.window.borderless = true
	end
end