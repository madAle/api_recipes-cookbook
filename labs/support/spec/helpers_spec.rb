# frozen_string_literal: true

require_relative 'spec_helper'

RSpec.describe Lab::Helpers do
  include described_class

  let(:session) { demo_session(secrets: ['recipe-lab-password']) }
  let(:refusal) { ->(response) { ApiRecipes::ResponseCodeNotAsExpected.new('/ping', 200, response) } }

  def lab = session

  describe '#call' do
    it 'returns the response and notes the call' do
      response = call(endpoint(name: 'demo.ping', code: 204), expect: 204)
      expect(response.code).to eq(204)
      expect(session.calls.names).to eq(['demo.ping'])
    end

    it 'accepts any 2xx when nothing is expected' do
      expect { call(endpoint(code: 201)) }.not_to raise_error
      expect { call(endpoint(code: 302)) }.to raise_error(RSpec::Expectations::ExpectationNotMetError)
    end

    it 'accepts a code, a range, or a list of both' do
      expect { call(endpoint(code: 503), expect: 503) }.not_to raise_error
      expect { call(endpoint(code: 404), expect: 400..499) }.not_to raise_error
      expect { call(endpoint(code: 503), expect: [200, 503]) }.not_to raise_error
      expect { call(endpoint(code: 204), expect: [200..204, 404]) }.not_to raise_error
      expect { call(endpoint(code: 500), expect: [200, 503]) }.to raise_error(RSpec::Expectations::ExpectationNotMetError)
    end

    it 'fails the example with the verb, the path without the query, the code and the start of the body' do
      wrong = endpoint(verb: :post, code: 500, body: '{"error":"recipe-lab-password is wrong"}')
      expect { call(wrong) }.to raise_error(RSpec::Expectations::ExpectationNotMetError) do |error|
        expect(error.message).to eq('POST /api/ping answered 500: expected 200..299. Body: {"error":"[FILTERED] is wrong"}')
      end
    end

    it 'notes a call also when its answer is not the expected one' do
      expect { call(endpoint(name: 'demo.things', code: 500)) }.to raise_error(RSpec::Expectations::ExpectationNotMetError)
      expect(session.calls.names).to eq(['demo.things'])
    end

    it 'returns the response of a code that the gem refuses, when the suite expects it' do
      response = call(endpoint(code: 404, error: refusal), expect: 404)
      expect(response.code).to eq(404)
    end

    it 'fails when the gem refuses a 2xx, because a user of the recipe would get an error' do
      expect { call(endpoint(code: 204, error: refusal), expect: 204) }
        .to raise_error(RSpec::Expectations::ExpectationNotMetError, /answered 204: the recipe refuses this code \(ok_code\)/)
    end

    it 'notes a call whose request left no line in the log of the gem' do
      call(endpoint(code: 200))
      call(endpoint(code: 404, error: refusal), expect: 404)
      expect(session.unlogged_calls).to eq(2)
    end

    it 'does not note a call whose request wrote its line in the log of the gem' do
      logging = endpoint(code: 200)
      answer = logging.run
      allow(logging).to receive(:run) do
        session.log.puts('D, DEBUG -- : POST http://127.0.0.1:51413/api/ping -> 200 (1.0ms)')
        answer
      end
      call(logging)
      expect(session.unlogged_calls).to eq(0)
    end

    it 'lets any other error through' do
      broken = endpoint(error: ->(_response) { IOError.new('connection refused') })
      expect { call(broken) }.to raise_error(IOError)
    end
  end

  describe '#data' do
    it 'is nil for no response and for a response without a body, and does not ask the gem' do
      empty = double('response', body: " \n")
      expect(data(nil)).to be_nil
      expect(data(empty)).to be_nil
    end

    it 'is the data of the response when there is a body' do
      expect(data(double('response', body: '{"a":1}', data: { 'a' => 1 }))).to eq('a' => 1)
    end
  end

  describe '#eventually' do
    it 'gives the first value that is not nil or false' do
      values = [nil, false, 'ready']
      expect(eventually(5, interval: 0) { values.shift }).to eq('ready')
    end

    it 'takes an error as no value yet' do
      steps = [-> { raise IOError }, -> { 3 }]
      expect(eventually(5, interval: 0) { steps.shift.call }).to eq(3)
    end

    it 'gives nil when the time is over' do
      expect(eventually(0, interval: 0) { nil }).to be_nil
    end
  end

  describe '#secret' do
    it 'declares a secret of the lab and returns it' do
      expect(secret('a-new-password')).to eq('a-new-password')
      expect(session.secrets.found_in('a-new-password')).to eq([2])
    end
  end

  describe '#usage_lines' do
    it 'gives the lines of Ruby of the Usage comment of the recipe' do
      expect(usage_lines).to eq(['demo = ApiRecipes.demo', 'demo.things.show(1).url'])
    end
  end
end
