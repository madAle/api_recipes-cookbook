# frozen_string_literal: true

require 'open3'
require 'shellwords'

module Lab
  # Runs `docker compose` for one lab: always with the name of its project and
  # its file, never through a shell, and nothing else of Docker. What a lab
  # starts belongs to its project, so `down` removes all of it and nothing more.
  class Compose
    PROJECT = /\A[a-z0-9][a-z0-9_-]*\z/
    LOCAL_PORT = /\A127\.0\.0\.1:(\d+)\z/

    # Runs argv with env added to the environment. Answers the output and
    # whether the command succeeded. A missing `docker` is a failure, not an
    # exception.
    RUNNER = lambda do |env, argv|
      stdout, stderr, status = Open3.capture3(env, *argv)
      [status.success? ? stdout : "#{stdout}#{stderr}", status.success?]
    rescue SystemCallError => e
      [e.message, false]
    end

    class << self
      attr_writer :runner

      def runner = @runner || RUNNER
    end

    attr_reader :project, :file

    def initialize(project:, file:, env: {}, runner: nil)
      raise ArgumentError, "not a name for a Compose project: #{project.inspect}" unless PROJECT.match?(project.to_s)

      @project = project.to_s
      @file = File.expand_path(file)
      @env = env.to_h { |name, value| [name.to_s, value.to_s] }.freeze
      @runner = runner || self.class.runner
    end

    # The words of a command: every one names the project and the file.
    def command(*args, profile: nil)
      ['docker', 'compose', '-p', @project, '-f', @file, *(profile ? ['--profile', profile.to_s] : []), *args.map(&:to_s)]
    end

    # True when Compose answers and so does the Docker daemon: `docker compose
    # version` answers also when the daemon is not running.
    def available?
      @runner.call(@env, %w[docker compose ls --quiet]).last
    end

    # Starts the services that have no profile and waits until they are healthy.
    def up(timeout: 180)
      run('up', '--detach', '--wait', '--wait-timeout', timeout)
      nil
    end

    # Removes every container, network and volume of the project, the services
    # of every profile included. It is the cleanup before a run and the stop
    # after it.
    def down
      run('down', '--volumes', '--remove-orphans', profile: '*')
      nil
    end

    # The port of this machine that reaches container_port of service. Only a
    # port bound to 127.0.0.1 is accepted.
    def port(service, container_port)
      answer = run('port', service, container_port).lines.map(&:strip).reject(&:empty?).last.to_s
      match = LOCAL_PORT.match(answer)
      raise Error, "the port #{container_port} of #{service} is not published on 127.0.0.1 only: #{answer.inspect}" unless match

      Integer(match[1])
    end

    # Starts one service of a profile, by name: the others are left as they are.
    def start(service, profile:)
      run('up', '--detach', service, profile: profile)
      nil
    end

    def stop(service, profile:)
      run('stop', service, profile: profile)
      nil
    end

    # The command that removes everything of the project, to type by hand.
    def down_command
      Shellwords.join(command('down', '--volumes', '--remove-orphans', profile: '*'))
    end

    private

    def run(*args, profile: nil)
      output, done = @runner.call(@env, command(*args, profile: profile))
      raise Error, "docker compose #{args.first} failed:\n#{output.to_s.lines.last(15).join}" unless done

      output.to_s
    end
  end
end
