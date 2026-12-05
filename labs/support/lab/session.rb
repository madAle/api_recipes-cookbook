# frozen_string_literal: true

require 'json'
require 'logger'
require 'stringio'

module Lab
  # One run of a lab: starts its services, configures the gem with the recipe
  # of the working copy, and at the end checks what the run did and stops what
  # it started.
  class Session
    NAME = /\A[a-z0-9][a-z0-9_-]*\z/
    REQUEST_LINE = / -> \d{3} \(/

    attr_reader :recipe, :calls, :secrets, :compose, :port, :log, :unlogged_calls

    # recipe:  the name of the recipe, and of the folder of the lab
    # service: the Compose service that answers the requests
    # port:    the port of that service inside its container
    # values:  given the port on this machine, what config.values holds for the recipe
    # secrets: every password the lab uses; a spec adds the ones it makes
    # ready:   given the api, true when the service can be used (optional)
    # banner:  given the api, a text for the first line of the run (optional)
    def initialize(recipe:, service:, port:, values:, secrets: [], ready: nil, banner: nil,
                   root: ROOT, compose: nil, out: $stdout, environment: ENV)
      raise ArgumentError, "not a name for a lab: #{recipe.inspect}" unless NAME.match?(recipe.to_s)

      @recipe = recipe.to_s
      @service = service.to_s
      @container_port = port
      @values = values
      @ready = ready
      @banner = banner
      @root = File.expand_path(root)
      @out = out
      @image_tag = environment['LAB_IMAGE_TAG'].to_s
      @keep = environment['LAB_KEEP'] == '1'
      @secrets = Secrets.new(secrets)
      @calls = Calls.new
      @log = StringIO.new
      @unlogged_calls = 0
      @compose = compose || Compose.new(project: "api-recipes-lab-#{@recipe}", file: File.join(lab_folder, 'compose.yml'),
                                        env: fixed_image? ? {} : { 'LAB_IMAGE_TAG' => @image_tag })
      @started = false
      @configured = false
    end

    def recipe_file = File.join(@root, 'recipes', "#{@recipe}.recipe.yml")

    def lab_folder = File.join(@root, 'labs', @recipe)

    def spec_files = Dir[File.join(lab_folder, 'spec', '**', '*_spec.rb')].sort

    # True when the run uses the image written in compose.yml: LAB_IMAGE_TAG is
    # not set, or is empty.
    def fixed_image? = @image_tag.empty?

    def api = ApiRecipes.public_send(@recipe)

    # What before(:suite) does.
    def start
      unless @compose.available?
        raise Error, "the #{@recipe} lab needs Docker with Compose, and Docker running: 'docker compose ls' did not answer. " \
                     'Start Docker and run again.'
      end

      # A cleanup that failed started nothing: the end of the run has nothing to stop.
      @compose.down
      @started = true
      @compose.up
      @port = @compose.port(@service, @container_port)
      configure
      wait_until_ready
      @out.puts(first_line)
    end

    # What after(:suite) does. complete says whether every example of the lab
    # ran. The services are stopped whatever the checks find.
    def finish(complete:)
      problems = []
      begin
        problems.concat(coverage_problems(complete)).concat(log_problems) if @configured
      ensure
        problems.concat(stop)
      end
      raise Error, problems.join("\n") unless problems.empty?
    end

    # Runs the block, which sends the request of one call through the gem, and
    # counts the call when the request left no line in the log of the gem: the
    # check for secrets would not see it. Gives what the block gives.
    def watch_request
      start = @log.string.bytesize
      answer = yield
      @unlogged_calls += 1 unless REQUEST_LINE.match?(@log.string.byteslice(start..).to_s)
      answer
    end

    # The first bytes of the body of a response, with the secrets replaced and
    # nothing a terminal obeys.
    def excerpt(body, size = 300)
      @secrets.redact(body).gsub(/[\p{C}\p{Zl}\p{Zp}]/, ' ')[0, size]
    end

    private

    def configure
      log = @log
      file = recipe_file
      values = { @recipe.to_sym => @values.call(@port) }
      ApiRecipes.configure do |config|
        config.logger = Logger.new(log).tap { |logger| logger.level = Logger::DEBUG }
        config.recipes_paths = [file]
        config.values = values
      end
      @configured = true
    end

    def wait_until_ready(seconds = 120)
      return unless @ready

      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      loop do
        return if ready?
        raise Error, "the #{@recipe} lab was not ready after #{seconds} seconds" if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

        sleep 1
      end
    end

    def ready?
      @ready.call(api) ? true : false
    rescue StandardError
      false
    end

    def first_line
      loaded = $LOADED_FEATURES.find { |feature| feature.end_with?('/api_recipes.rb') }
      image = fixed_image? ? 'the image of compose.yml' : "LAB_IMAGE_TAG=#{@image_tag}"
      line = "lab #{@recipe}: api_recipes #{ApiRecipes::VERSION} from #{loaded}, json #{JSON::VERSION}, #{image}, " \
             "service at 127.0.0.1:#{@port}"
      @banner ? "#{line}, #{@banner.call(api)}" : line
    end

    def coverage_problems(complete)
      definition = api.definition
      all = Calls.of(definition)
      missed = @calls.missed(definition)
      unless complete
        @out.puts("lab #{@recipe}: partial run, #{all.size - missed.size} of #{all.size} calls of the recipe made; " \
                  'the check that every call was made is skipped')
        return []
      end
      if missed.empty?
        @out.puts("lab #{@recipe}: every call of the recipe was made (#{all.size})")
        return []
      end
      ["calls of the #{@recipe} recipe that the run did not make (#{missed.size} of #{all.size}): #{missed.join(', ')}"]
    end

    def log_problems
      text = @log.string
      problems = []
      if @unlogged_calls.positive?
        problems << "calls whose request left no line in the log of the gem (#{@unlogged_calls}): " \
                    'the check for secrets did not see them'
      end
      found = @secrets.found_in(text)
      unless found.empty?
        problems << "the log of the gem holds a secret of the lab: number #{found.join(', ')} of #{@secrets.size}, " \
                    'in the order they were declared'
      end
      problems
    end

    def stop
      return [] unless @started

      if @keep
        @out.puts("lab #{@recipe}: LAB_KEEP=1, the services stay up at 127.0.0.1:#{@port}. Stop them with: #{@compose.down_command}")
        return []
      end
      @compose.down
      []
    rescue Error => e
      ["the #{@recipe} lab could not be stopped: #{e.message}"]
    end
  end
end
