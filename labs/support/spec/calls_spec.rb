# frozen_string_literal: true

require_relative 'spec_helper'

RSpec.describe Lab::Calls do
  def definition(*calls)
    double('definition', routes: calls.map { |call| double('route', call: call) })
  end

  it 'names a call without its arguments, wherever they are' do
    names = described_class.of(definition('demo.things', 'demo.things.show(id)', 'demo.pairs(a, b).create', 'demo.x(a).y(b)'))
    expect(names).to eq(%w[demo.things demo.things.show demo.pairs.create demo.x.y])
  end

  it 'gives the names that Endpoint#definition.full_name gives' do
    ApiRecipes.configure do |config|
      config.logger = Logger.new(IO::NULL)
      config.recipes_paths = [File.join(fixtures, 'recipes', 'demo.recipe.yml')]
    end
    demo = ApiRecipes.demo
    expect(described_class.of(demo.definition)).to eq(%w[demo.things demo.things.show demo.ping])
    expect(demo.things.show(1).definition.full_name).to eq('demo.things.show')
  end

  it 'tells the calls that were made from the ones that were not' do
    calls = described_class.new
    calls.record('demo.things')
    calls.record('demo.things')
    calls.record('demo.not-of-the-recipe')
    recipe = definition('demo.things', 'demo.things.show(id)', 'demo.ping')
    expect(calls.made(recipe)).to eq(['demo.things'])
    expect(calls.missed(recipe)).to eq(%w[demo.things.show demo.ping])
    expect(calls.total).to eq(3)
    expect(calls.names).to eq(%w[demo.things demo.not-of-the-recipe])
  end
end
