# frozen_string_literal: true

# 1862 games saved before the "merge option before home token" rules change
# stop replaying where a company that had to upgrade its home hex before
# placing its marker now gets the Merge decision first. The recorded home
# upgrade arrives while the game waits on Merge; the pass that followed it is
# the answer to Merge. Swapping the two (and their auto actions) repairs the
# history: the same repair as upstream's
# scripts/migrate_1862_home_upgrade_merge.rb.
module Repair1862
  module_function

  # Takes a game's data (with its stored actions) and returns
  # [actions, swaps]: the repaired, flattened action list and how many swaps
  # were made. Raises Engine::GameError if the game stops for another reason.
  def repair(data, max_swaps: 50)
    actions = Engine::Retcon.flatten(data['actions'] || [])
    swaps = 0
    loop do
      game = Engine::Game.load(data.merge('actions' => actions))
      return [actions, swaps] unless game.exception

      index = actions.index { |a| a['id'] == game.last_processed_action }
      broken = index && actions[index]
      following = index && actions[index + 1]
      before = index && Engine::Game.load(data.merge('actions' => actions.first(index)))
      fixable = broken && following && !before.exception &&
                broken['type'] == 'lay_tile' &&
                before.active_step.is_a?(Engine::Game::G1862::Step::Merge) &&
                before.round.upgrade_before_token.map(&:id).include?(broken['entity']) &&
                following['type'] == 'pass' && following['entity'] == broken['entity']
      unless fixable
        raise Engine::GameError, "Stops at action #{game.last_processed_action} for another reason: " \
                                 "#{game.exception.message}"
      end
      raise Engine::GameError, 'Too many repairs' if (swaps += 1) > max_swaps

      swap(actions, index)
    end
  end

  # Swaps an action with the next one, keeping ids in order and moving the
  # auto actions with their position (they follow whatever came second).
  def swap(actions, index)
    first = actions[index]
    second = actions[index + 1]
    first_auto = first.delete('auto_actions')
    second_auto = second.delete('auto_actions')
    first['id'], second['id'] = second['id'], first['id']
    second['auto_actions'] = first_auto if first_auto
    first['auto_actions'] = second_auto if second_auto
    actions[index] = second
    actions[index + 1] = first
  end
end
