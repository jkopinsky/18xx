# frozen_string_literal: true

# Repairs 1862 games saved before the "merge option before home token" rules
# change (see lib/repair_1862.rb), which otherwise stop replaying where a
# company upgrades its home hex. Games that replay already are left alone.
# The old history of a repaired game is saved to db/retcon_backups first.
#
# Usage:
#   bundle exec ruby scripts/table_repair_1862.rb            # every 1862 game
#   bundle exec ruby scripts/table_repair_1862.rb GAME_ID    # one game

require 'json'
require_relative '../db'
require_relative '../models'
require 'require_all'
require_rel '../models'
require_relative '../lib/engine'
require_relative '../lib/table_accounts'
require_relative '../lib/table_history'
require_relative '../lib/repair_1862'

LOGGER.level = ::Logger::WARN

games = Game.where(title: '1862')
games = games.where(id: Integer(ARGV[0])) if ARGV[0]
abort('No 1862 games found') if games.empty?

fallback_user = TableAccounts.table_user&.id
games.order(:id).each do |game|
  data = JSON.parse(JSON.generate(game.to_h(include_actions: true)))
  begin
    actions, swaps = Repair1862.repair(data)
  rescue Engine::GameError => e
    puts "Game #{game.id}: not repaired. #{e.message}"
    next
  end
  if swaps.zero?
    puts "Game #{game.id}: replays already, nothing to do."
    next
  end

  backup = TableHistory.backup!(game)
  DB.transaction do
    Action.where(game_id: game.id).delete
    actions.each do |action|
      user_id = action['user'].is_a?(Integer) ? action['user'] : fallback_user
      Action.create(game_id: game.id, user_id: user_id, action_id: action['id'],
                    action: Sequel.pg_jsonb_wrap(action))
    end
    check = Engine::Game.load(JSON.parse(JSON.generate(game.reload.to_h(include_actions: true))))
    if check.exception
      puts "Game #{game.id}: repair didn't replay cleanly (#{check.exception.message}); left unchanged."
      raise Sequel::Rollback
    end
    puts "Game #{game.id}: repaired (#{swaps} home upgrade#{swaps == 1 ? '' : 's'} moved after the merge " \
         "decision). Old history saved to #{backup}. Reload the game page."
  end
end
