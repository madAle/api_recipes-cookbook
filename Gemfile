# frozen_string_literal: true

source 'https://rubygems.org'

# The published gem, as a user installs it. API_RECIPES_PATH=/path/to/api_recipes
# takes the gem from a checkout instead. An empty value counts as not set.
checkout = ENV['API_RECIPES_PATH'].to_s
if checkout.empty?
  gem 'api_recipes', '>= 3.0.0.beta5'
else
  gem 'api_recipes', path: checkout
end

# Named so that the labs run with json 3: without this line Bundler loads the
# json that comes with Ruby.
gem 'json', '>= 3.0'
gem 'rspec', '~> 3.13'
