# frozen_string_literal: true

require './spec/spec_helper'
require 'json'
require './lib/repair_1862'

module Engine
  describe Repair1862 do
    # The 1862 stock market fixture as it was recorded before the "merge
    # option before home token" rules change.
    let(:old_data) { JSON.parse(File.read(File.join(__dir__, 'stock_market_before_merge_change.json'))) }
    let(:new_data) do
      JSON.parse(File.read(File.join(__dir__, '..', '..', '..', '..', 'fixtures', '1862',
                                     '1862_game_end_stock_market.json')))
    end

    it 'stops replaying without the repair' do
      expect(Game.load(old_data).exception.message).to include('Blocking step Merge cannot process action lay_tile')
    end

    it 'moves the home upgrade after the merge decision, as upstream repaired the same game' do
      actions, swaps = Repair1862.repair(old_data)
      expect(swaps).to eq(1)

      game = Game.load(old_data.merge('actions' => actions))
      expect(game.exception).to be_nil
      expect(game.result).to eq(Game.load(new_data).result)
      sequence = ->(list) { Retcon.flatten(list).map { |a| [a['type'], a['entity']] } }
      expect(sequence.call(actions)).to eq(sequence.call(new_data['actions']))
    end

    it 'leaves a game that replays alone' do
      _actions, swaps = Repair1862.repair(new_data)
      expect(swaps).to eq(0)
    end

    describe 'Fix history on a game saved before the rules change' do
      it 'asks for the new merge decision first and keeps the recorded home upgrade' do
        live = Game.load(old_data)
        session = Retcon::Session.new(old_data, original_game: live)
        stop = session.source_ids.index(live.last_processed_action) + 1
        result = session.replay_from(stop)

        expect(result).to be_broken
        recorded = session.broken_recorded_action
        expect(recorded['type']).to eq('lay_tile')
        expect(result.suggestion['choice']).to eq('move')

        pass = { 'type' => 'pass', 'entity' => recorded['entity'], 'entity_type' => 'corporation' }
        expect(session.resolve_mode(pass)).to eq(:insert)
        after = session.resolve(pass)
        expect(after.game.hex_by_id(recorded['hex']).tile.name).to eq(recorded['tile'].split('-').first)
      end
    end
  end
end
