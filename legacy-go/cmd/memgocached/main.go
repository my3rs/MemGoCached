package main

import (
	"log"

	"github.com/egoist/mygo"
	myui "github.com/egoist/mygo/ui"

	"memgocached/internal/config"
	"memgocached/internal/ui"
)

func main() {
	store, err := config.Load(config.DefaultPath())
	if err != nil {
		log.Printf("加载配置失败，使用默认配置: %v", err)
		store, _ = config.Load("")
	}

	app := ui.NewApp(store)

	mygo.App.WhenReady(func() {
		mygo.App.SetMenu(app.BuildMenu())
		win := mygo.NewWindow(mygo.WindowOptions{
			Title:   "MemGoCached - Memcached 教学管理工具",
			Width:   1180,
			Height:  740,
			Content: myui.View(app.View),
		})
		app.AttachWindow(win)
	})

	if err := mygo.App.Run(); err != nil {
		log.Fatal(err)
	}
}
