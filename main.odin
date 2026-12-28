package main

import "lve"

main :: proc() {
	app := lve.first_app_init(2560, 1440)
	lve.first_app_run(app)
	lve.first_app_destroy(app)
}
