# frozen_string_literal: true

require_relative 'spec_helper'

RSpec.describe Lab::Compose do
  let(:ran) { [] }
  let(:answers) { {} }
  let(:runner) do
    lambda do |env, argv|
      ran << [env, argv]
      answers.fetch(argv[6], ['', true])
    end
  end
  let(:compose) do
    described_class.new(project: 'api-recipes-lab-demo', file: '/cookbook/labs/demo/compose.yml',
                        env: { 'LAB_IMAGE_TAG' => '4-management' }, runner: runner)
  end
  let(:prefix) { %w[docker compose -p api-recipes-lab-demo -f /cookbook/labs/demo/compose.yml] }

  def argv = ran.map(&:last)

  it 'starts the services and waits for them' do
    compose.up
    expect(argv).to eq([prefix + %w[up --detach --wait --wait-timeout 180]])
  end

  it 'removes everything of the project, the services of every profile included' do
    compose.down
    expect(argv).to eq([prefix + ['--profile', '*', 'down', '--volumes', '--remove-orphans']])
  end

  it 'starts and stops one service of a profile by its name' do
    compose.start('stream-client', profile: 'clients')
    compose.stop('stream-client', profile: 'clients')
    expect(argv).to eq([prefix + %w[--profile clients up --detach stream-client],
                        prefix + %w[--profile clients stop stream-client]])
  end

  it 'reads the port that is published on 127.0.0.1' do
    answers['port'] = ["127.0.0.1:51413\n", true]
    expect(compose.port('rmq1', 15_672)).to eq(51_413)
    expect(argv).to eq([prefix + %w[port rmq1 15672]])
  end

  it 'refuses a port that is not published on 127.0.0.1 only' do
    ['0.0.0.0:51413', '[::]:51413', '', "127.0.0.1:51413\n0.0.0.0:51413", '127.0.0.1:51413 extra'].each do |answer|
      answers['port'] = ["#{answer}\n", true]
      expect { compose.port('rmq1', 15_672) }.to raise_error(Lab::Error, /not published on 127.0.0.1 only/)
    end
  end

  it 'names the project and the file in every command, and gives every command the same environment' do
    answers['port'] = ["127.0.0.1:51413\n", true]
    compose.down
    compose.up
    compose.port('rmq1', 15_672)
    compose.start('stream-client', profile: 'clients')
    compose.stop('stream-client', profile: 'clients')
    expect(argv.map { |words| words.first(6) }.uniq).to eq([prefix])
    expect(ran.map(&:first).uniq).to eq([{ 'LAB_IMAGE_TAG' => '4-management' }])
  end

  it 'gives the runner words, never a line for a shell' do
    compose.down
    expect(argv.first).to all(be_a(String))
    expect(argv.first).to include('*')
  end

  it 'refuses a project name that Compose would not take as it is' do
    ['Bad', 'has space', '-starts-with-a-hyphen', '', "name\nrm", 'a;b'].each do |name|
      expect { described_class.new(project: name, file: 'compose.yml', runner: runner) }
        .to raise_error(ArgumentError, /not a name for a Compose project/)
    end
  end

  it 'makes the path of the file absolute, so that the folder of the run does not matter' do
    relative = described_class.new(project: 'demo', file: 'labs/demo/compose.yml', runner: runner)
    expect(relative.file).to eq(File.expand_path('labs/demo/compose.yml'))
  end

  it 'raises with the last lines of the output when a command fails' do
    answers['up'] = ["line 1\nno such image\n", false]
    expect { compose.up }.to raise_error(Lab::Error, /docker compose up failed:\nline 1\nno such image/)
  end

  it 'says whether Docker with Compose answers, its daemon included' do
    expect(compose.available?).to be(true)
    expect(argv).to eq([%w[docker compose ls --quiet]])
    down = described_class.new(project: 'demo', file: 'compose.yml', runner: ->(_env, _argv) { ['Cannot connect', false] })
    expect(down.available?).to be(false)
  end

  it 'is not available when Compose answers and the daemon does not' do
    no_daemon = lambda do |_env, words|
      words.include?('version') ? ['Docker Compose version v2.40.0', true] : ['Cannot connect to the Docker daemon', false]
    end
    expect(described_class.new(project: 'demo', file: 'compose.yml', runner: no_daemon).available?).to be(false)
  end

  it 'takes a program that is not installed as a failure, not as an error' do
    output, done = described_class::RUNNER.call({}, ['api-recipes-lab-no-such-program'])
    expect(done).to be(false)
    expect(output).to include('api-recipes-lab-no-such-program')
  end

  it 'writes the command that removes everything, to type by hand' do
    expect(compose.down_command)
      .to eq('docker compose -p api-recipes-lab-demo -f /cookbook/labs/demo/compose.yml --profile \* down --volumes --remove-orphans')
  end

  it 'cannot reach Docker from the specs of the kit' do
    real = described_class.new(project: 'demo', file: 'compose.yml')
    expect { real.available? }.to raise_error(RuntimeError, /never start Docker/)
  end
end
