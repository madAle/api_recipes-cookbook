# frozen_string_literal: true

require_relative 'spec_helper'

RSpec.describe Lab::Secrets do
  it 'gives back the secret it is given, and keeps one copy of it' do
    secrets = described_class.new(['recipe-lab-password'])
    expect(secrets.add('another-password')).to eq('another-password')
    secrets.add('another-password')
    expect(secrets.size).to eq(2)
  end

  it 'replaces every declared secret in a text' do
    secrets = described_class.new(%w[recipe-lab-password another-password])
    text = 'amqp://lab:recipe-lab-password@rmq1 and another-password, twice: recipe-lab-password'
    expect(secrets.redact(text)).to eq('amqp://lab:[FILTERED]@rmq1 and [FILTERED], twice: [FILTERED]')
  end

  it 'replaces the longest secret first, so that nothing of it is left' do
    secrets = described_class.new(%w[lab-password lab-password-of-the-shovel])
    expect(secrets.redact('x lab-password-of-the-shovel y')).to eq('x [FILTERED] y')
  end

  it 'refuses a secret that is nil, empty or shorter than 8 characters' do
    secrets = described_class.new
    [nil, '', 'short', :'a-symbol-password'].each do |value|
      expect { secrets.add(value) }.to raise_error(ArgumentError, /at least 8 characters/)
    end
    expect(secrets.redact('a short text')).to eq('a short text')
  end

  it 'says which secrets a text holds by their position, never by their value' do
    secrets = described_class.new(%w[first-password second-password third-password])
    found = secrets.found_in("DEBUG GET /x\nsecond-password\nthird-password")
    expect(found).to eq([2, 3])
    expect(secrets.found_in('nothing here')).to eq([])
  end

  it 'redacts a text of bytes that are not valid text' do
    secrets = described_class.new(['recipe-lab-password'])
    text = "\xFF\xFE recipe-lab-password".b
    expect(secrets.redact(text)).to eq('?? [FILTERED]')
  end

  it 'does not change the text it is given' do
    text = 'recipe-lab-password'.dup
    described_class.new(['recipe-lab-password']).redact(text)
    expect(text).to eq('recipe-lab-password')
  end
end
