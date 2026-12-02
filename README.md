# Elixir gRPC server fails gzip calls from Python, C++ and Ruby clients

**Problem:** these clients send the header with spaces:

    grpc-accept-encoding: identity, deflate, gzip

`grpc_server` 1.1.0 does not find `gzip` in that list, so a gzip reply fails.

## See it yourself

You only need Elixir:

    elixir repro.exs

It starts a small server and sends the same gzip call twice:

```
1. grpc-accept-encoding: identity,deflate,gzip
   OK

2. grpc-accept-encoding: identity, deflate, gzip
   FAILED (grpc-status 13): A unaccepted encoding gzip is set, valid are: identity, deflate, gzip

Bug reproduced: call 2 fails only because of the spaces.
```

## With a real Python client

    elixir repro.exs --serve
    pip install grpcio && python3 client.py

```
no compression: INTERNAL: A unaccepted encoding gzip is set, valid are: identity, deflate, gzip
gzip: INTERNAL: A unaccepted encoding gzip is set, valid are: identity, deflate, gzip
```

## Why

`grpc_server/lib/grpc/server/adapters/cowboy/handler.ex` splits the header on
`","` and keeps the spaces. The list holds `" gzip"`, never `"gzip"`:

```elixir
String.split(s, ",")
```

It only happens when the server compresses the reply
(`GRPC.Server.set_compressor/2`).

## Fix

Trim each name:

```elixir
s |> String.split(",") |> Enum.map(&String.trim/1)
```
