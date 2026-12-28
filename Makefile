.DEFAULT_GOAL := dev_up_b
CONTAINER_COMPOSE ?= $(CONTAINER_ENGINE) compose
CONTAINER_ENGINE ?= docker

clean:
	sudo rm -rfv build/ public/assets/*.js public/assets/*.js.map public/assets/*.js.gz public/assets/version.json

cleandeps:
	sudo rm -rfv public/assets/deps.js

# ensure ./db/data exists and is not owned by root
data_dir:
	./scripts/data_dir.sh $(CONTAINER_ENGINE)

# ensure the required environment variables exist when running with prod config
ensure_prod_env:
	./scripts/ensure_prod_env.sh

# manage the override symlink
clean_link:
	rm -f docker-compose.override.yml
dev_link : clean_link
	ln -s docker-compose.dev.yml docker-compose.override.yml
prod_link : clean_link
	ln -s docker-compose.prod.yml docker-compose.override.yml

# dev config, run locally
dev_build : dev_link data_dir
	$(CONTAINER_COMPOSE) build
dev_up : dev_link data_dir
	$(CONTAINER_COMPOSE) up
dev_up_b : dev_link data_dir
	$(CONTAINER_COMPOSE) up --build

# table mode: a private server for one game table (see TABLE_MODE.md)
TABLE_COMPOSE = $(CONTAINER_COMPOSE) -f docker-compose.yml -f docker-compose.dev.yml -f docker-compose.table.yml
# The web and queue services share one image; build it once, then start both
# (building both at once can collide on the image name with newer Docker).
table_up : data_dir
	$(TABLE_COMPOSE) build rack
	$(TABLE_COMPOSE) up
table_down :
	$(TABLE_COMPOSE) down
# make table_import FILE=table_games/mygame.json
table_import :
	$(TABLE_COMPOSE) exec rack bundle exec ruby scripts/import_table_game.rb $(FILE)

# make table_rule GAME=12 RULE=gb_destination_p4   (OFF=1 turns it off; ANYWAY=1 saves it even if a later move breaks)
table_rule :
	$(TABLE_COMPOSE) exec rack bundle exec ruby scripts/table_rule.rb $(GAME) $(RULE) $(if $(OFF),--off,) $(if $(ANYWAY),--anyway,)

# make table_repair_1862 [GAME=12]   repairs 1862 games saved before the Dec 2026 1862 update
table_repair_1862 :
	$(TABLE_COMPOSE) exec rack bundle exec ruby scripts/table_repair_1862.rb $(GAME)

# prod config, run locally
prod_build : prod_link data_dir ensure_prod_env
	$(CONTAINER_COMPOSE) build
prod_up : prod_link data_dir ensure_prod_env
	$(CONTAINER_COMPOSE) up
prod_up_b : prod_link data_dir ensure_prod_env
	$(CONTAINER_COMPOSE) up --build
prod_up_b_d : prod_link data_dir ensure_prod_env
	$(CONTAINER_COMPOSE) up --build --detach
prod_rack_up_b_d : prod_link data_dir ensure_prod_env
	$(CONTAINER_COMPOSE) up --build --no-deps --detach rack && \
		$(CONTAINER_COMPOSE) up --build --no-deps --detach queue && \
		sleep 20 && \
		$(CONTAINER_COMPOSE) up --build --no-deps --detach rack_backup

# remotely deploy latest master in prod
prod_deploy : clean
	$(CONTAINER_COMPOSE) run rack rake precompile && \
		rsync --verbose --checksum public/pinned/*.js.gz deploy@18xx:~/18xx/public/pinned/ && \
		rsync --verbose --checksum public/assets/*.js public/assets/*.js.gz public/assets/version.json deploy@18xx:~/18xx/public/assets/ && \
		ssh -t -l deploy 18xx "source ~/.profile && cd ~/18xx/ && git pull && make prod_rack_up_b_d && make tag"

# tag currently checked out commit with date in public/assets/version.json
tag:
	./scripts/tag_deployment.sh $(CONTAINER_COMPOSE)

style:
	$(CONTAINER_COMPOSE) exec rack rubocop -A

test:
	$(CONTAINER_COMPOSE) exec rack rake

fixture_format:
	$(CONTAINER_COMPOSE) exec rack rake fixture_format[*]
