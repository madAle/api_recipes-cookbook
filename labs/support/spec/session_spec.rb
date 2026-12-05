# frozen_string_literal: true

require_relative 'spec_helper'

RSpec.describe Lab::Session do
  def record_all(session)
    Lab::Calls.of(session.api.definition).each { |name| session.calls.record(name) }
  end

  def write_request(session)
    session.log.puts('D, DEBUG -- : GET http://127.0.0.1:51413/things -> 200 (1.2ms)')
  end

  describe 'where things are' do
    it 'finds the recipe, the Compose file and the spec files from the root, whatever the folder of the run' do
      session = Dir.chdir('/') { described_class.new(recipe: 'rabbitmq', service: 'rmq1', port: 15_672, values: ->(_port) { {} }) }
      expect(session.recipe_file).to eq(File.join(Lab::ROOT, 'recipes', 'rabbitmq.recipe.yml'))
      expect(session.compose.file).to eq(File.join(Lab::ROOT, 'labs', 'rabbitmq', 'compose.yml'))
      expect(session.compose.project).to eq('api-recipes-lab-rabbitmq')
      expect(File.basename(Lab::ROOT)).not_to eq('labs')
    end

    it 'lists the spec files of the lab' do
      names = demo_session.spec_files.map { |file| file.delete_prefix("#{fixtures}/") }
      expect(names).to eq(%w[labs/demo/spec/one_spec.rb labs/demo/spec/two_spec.rb])
    end

    it 'refuses a name that is not the name of a recipe' do
      ['../demo', 'Demo', '', 'a b'].each do |name|
        expect { described_class.new(recipe: name, service: 'web', port: 1, values: ->(_port) { {} }) }
          .to raise_error(ArgumentError, /not a name for a lab/)
      end
    end
  end

  describe 'the image' do
    def environment_of_compose(environment)
      seen = nil
      Lab::Compose.runner, before = ->(env, _argv) { seen = env and ['', true] }, Lab::Compose.runner
      session = described_class.new(recipe: 'demo', service: 'web', port: 1, values: ->(_port) { {} }, environment: environment)
      session.compose.available?
      [session, seen]
    ensure
      Lab::Compose.runner = before
    end

    it 'is the one of compose.yml when LAB_IMAGE_TAG is not set, and when it is empty' do
      [{}, { 'LAB_IMAGE_TAG' => '' }].each do |environment|
        session, seen = environment_of_compose(environment)
        expect(session.fixed_image?).to be(true)
        expect(seen).to eq({})
      end
    end

    it 'is the one of LAB_IMAGE_TAG, given to every command of Compose' do
      session, seen = environment_of_compose('LAB_IMAGE_TAG' => '4-management')
      expect(session.fixed_image?).to be(false)
      expect(seen).to eq('LAB_IMAGE_TAG' => '4-management')
    end
  end

  describe '#start' do
    it 'removes what an earlier run left, starts the services, reads the port and configures the gem' do
      session = demo_session
      session.start
      expect(fake_compose.asked).to eq([:available?, :down, :up, [:port, 'web', 8080]])
      expect(session.port).to eq(51_413)
      expect(session.api.things.show(1).url.to_s).to eq('https://example.test:51413/things/1')
    end

    it 'reads the recipe of the working copy' do
      session = demo_session
      session.start
      expect(Lab::Calls.of(session.api.definition)).to eq(%w[demo.things demo.things.show demo.ping])
    end

    it 'fails, and starts nothing, when Docker does not answer' do
      fake_compose.available = false
      session = demo_session
      expect { session.start }.to raise_error(Lab::Error, /needs Docker with Compose.*Start Docker and run again/)
      expect(fake_compose.asked).to eq([:available?])
      expect { session.finish(complete: true) }.not_to raise_error
      expect(fake_compose.asked).to eq([:available?])
    end

    it 'fails, and leaves nothing to stop at the end, when the cleanup before the start fails' do
      fake_compose.fail_down = true
      session = demo_session
      expect { session.start }.to raise_error(Lab::Error, 'docker compose down failed')
      expect { session.finish(complete: true) }.not_to raise_error
      expect(fake_compose.asked).to eq([:available?, :down])
    end

    it 'waits until the lab says that the service is ready' do
      answers = [false, false, true]
      session = demo_session(ready: ->(_api) { answers.shift })
      allow(session).to receive(:sleep)
      session.start
      expect(answers).to be_empty
      expect(session).to have_received(:sleep).twice
    end

    it 'takes an error of the readiness check as not ready yet' do
      answers = [-> { raise IOError, 'connection refused' }, -> { true }]
      session = demo_session(ready: ->(_api) { answers.shift.call })
      allow(session).to receive(:sleep)
      expect { session.start }.not_to raise_error
    end

    it 'writes one line that says which gem, which json, which image and which address' do
      demo_session(banner: ->(_api) { 'Demo 1.2.3' }).start
      line = output.string.lines.first
      expect(line).to start_with("lab demo: api_recipes #{ApiRecipes::VERSION} from ")
      expect(line).to include('/api_recipes.rb, ', "json #{JSON::VERSION}, ", 'the image of compose.yml, ',
                              'service at 127.0.0.1:51413, Demo 1.2.3')
    end

    it 'names LAB_IMAGE_TAG in that line when the image is not the fixed one' do
      demo_session(environment: { 'LAB_IMAGE_TAG' => '4-management' }).start
      expect(output.string.lines.first).to include('LAB_IMAGE_TAG=4-management, ')
    end
  end

  describe '#finish' do
    let(:session) { demo_session.tap(&:start) }

    it 'passes a complete run that made every call, and stops the services' do
      record_all(session)
      write_request(session)
      session.finish(complete: true)
      expect(output.string).to include('lab demo: every call of the recipe was made (3)')
      expect(fake_compose.asked.last).to eq(:down)
    end

    it 'fails a complete run that missed a call, names the call, and still stops the services' do
      session.calls.record('demo.things')
      session.calls.record('demo.things.show')
      write_request(session)
      expect { session.finish(complete: true) }
        .to raise_error(Lab::Error, 'calls of the demo recipe that the run did not make (1 of 3): demo.ping')
      expect(fake_compose.asked.last).to eq(:down)
    end

    it 'does not check the calls of a partial run, and says how many were made' do
      session.calls.record('demo.things')
      write_request(session)
      expect { session.finish(complete: false) }.not_to raise_error
      expect(output.string).to include('lab demo: partial run, 1 of 3 calls of the recipe made; ' \
                                       'the check that every call was made is skipped')
      expect(fake_compose.asked.last).to eq(:down)
    end

    it 'fails when the log of the gem holds a declared secret, without showing it' do
      session.secrets.add('first-password')
      session.secrets.add('second-password')
      record_all(session)
      write_request(session)
      session.log.puts('GET http://lab:second-password@127.0.0.1/ -> 200 (1.0ms)')
      expect { session.finish(complete: true) }.to raise_error(Lab::Error) do |error|
        expect(error.message).to eq('the log of the gem holds a secret of the lab: number 2 of 2, in the order they were declared')
      end
      expect(fake_compose.asked.last).to eq(:down)
    end

    it 'checks the log of a partial run too' do
      session.secrets.add('first-password')
      session.log.puts('first-password')
      expect { session.finish(complete: false) }.to raise_error(Lab::Error, /holds a secret of the lab: number 1 of 1/)
    end

    it 'fails when a call left no request line, even when the log holds other requests' do
      record_all(session)
      write_request(session) # as ready: and banner: do before the first example
      session.watch_request { :answer }
      expect { session.finish(complete: true) }
        .to raise_error(Lab::Error, 'calls whose request left no line in the log of the gem (1): ' \
                                    'the check for secrets did not see them')
    end

    it 'passes when every call left its request line' do
      record_all(session)
      answer = session.watch_request do
        write_request(session)
        :answer
      end
      expect(answer).to eq(:answer)
      expect { session.finish(complete: true) }.not_to raise_error
    end

    it 'receives in its log what the gem writes' do
      log = session.log
      ApiRecipes.logger.debug('GET http://127.0.0.1:51413/things -> 200 (1.2ms)')
      expect(log.string).to match(Lab::Session::REQUEST_LINE)
    end

    it 'reports every problem at once' do
      session.secrets.add('first-password')
      session.calls.record('demo.things')
      session.watch_request { :answer }
      session.log.puts('first-password')
      expect { session.finish(complete: true) }.to raise_error(Lab::Error) do |error|
        expect(error.message.lines.size).to eq(3)
      end
    end

    it 'leaves the services up with LAB_KEEP=1, and writes the command that stops them' do
      kept = demo_session(environment: { 'LAB_KEEP' => '1' }).tap(&:start)
      asked = fake_compose.asked.dup
      kept.finish(complete: false)
      expect(fake_compose.asked).to eq(asked)
      expect(output.string).to include('LAB_KEEP=1, the services stay up at 127.0.0.1:51413. ' \
                                       'Stop them with: docker compose -p api-recipes-lab-demo down')
    end

    it 'stops the services with any other value of LAB_KEEP' do
      other = demo_session(environment: { 'LAB_KEEP' => '' }).tap(&:start)
      other.finish(complete: false)
      expect(fake_compose.asked.last).to eq(:down)
    end

    it 'says so when the services cannot be stopped' do
      record_all(session)
      write_request(session)
      fake_compose.fail_down = true
      expect { session.finish(complete: true) }
        .to raise_error(Lab::Error, 'the demo lab could not be stopped: docker compose down failed')
    end

    it 'stops the services when a check raises' do
      allow(session.calls).to receive(:missed).and_raise(NoMethodError, 'routes')
      expect { session.finish(complete: true) }.to raise_error(NoMethodError)
      expect(fake_compose.asked.last).to eq(:down)
    end
  end

  describe '#excerpt' do
    it 'cuts a body, replaces the secrets before cutting, and leaves nothing a terminal obeys' do
      session = demo_session(secrets: ['recipe-lab-password'])
      body = "#{'x' * 290}recipe-lab-password \e[31mred\u202E"
      text = session.excerpt(body)
      expect(text).to eq("#{'x' * 290}[FILTERED]")
      expect(session.excerpt("a\e[31mb\u202Ec\n")).to eq('a [31mb c ')
    end
  end
end
