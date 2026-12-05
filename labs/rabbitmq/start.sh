#!/bin/sh
# The same cookie on every node, written before the server starts.
printf '%s' 'recipe-lab-cookie-not-a-secret' > /var/lib/rabbitmq/.erlang.cookie
chown rabbitmq:rabbitmq /var/lib/rabbitmq/.erlang.cookie
chmod 400 /var/lib/rabbitmq/.erlang.cookie
exec docker-entrypoint.sh rabbitmq-server
