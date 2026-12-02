# grpc_server refuses a gzip call when `grpc-accept-encoding` has spaces

`grpc_server` 1.1.0 answers `INTERNAL` to a gzip call when the server compresses
the reply and the client lists the encodings it accepts with a space after each
comma:

    grpc-accept-encoding: identity, deflate, gzip

grpc-core clients (Python, C++, Ruby) send the list this way. The Elixir client
and grpc-js send it without spaces, so they are not affected.

## Run it

    elixir repro.exs

One file: it starts a server with `compressors: [GRPC.Compressor.Gzip]` whose
handler calls `GRPC.Server.set_compressor/2`, then sends the same gzip call
twice, changing only the spaces in `grpc-accept-encoding`.

```
grpc-accept-encoding: identity,deflate,gzip
  grpc-status:  0 (OK)
  grpc-encoding of the reply: gzip
  grpc-message:

grpc-accept-encoding: identity, deflate, gzip
  grpc-status:  13 (FAILED)
  grpc-encoding of the reply: gzip
  grpc-message: A unaccepted encoding gzip is set, valid are: identity, deflate, gzip
```

The message says gzip is not accepted and lists gzip as accepted.

With a real Python client:

    elixir repro.exs --serve
    pip install grpcio && python3 client.py

```
no compression: INTERNAL: A unaccepted encoding gzip is set, valid are: identity, deflate, gzip
gzip: INTERNAL: A unaccepted encoding gzip is set, valid are: identity, deflate, gzip
```

Both fail: the server compresses every reply here, and grpc-core sends the
spaced list on every call.

## Cause

`grpc_server/lib/grpc/server/adapters/cowboy/handler.ex` splits the header on
`","` and keeps the spaces, so the list holds `" gzip"` and never `"gzip"`:

```elixir
accepted_encodings =
  case :cowboy_req.header("grpc-accept-encoding", req) do
    s when is_binary(s) -> String.split(s, ",")
    _ -> []
  end

if compressor && !Enum.member?(accepted_encodings, compressor.name()) do
```

## Fix

Trim each name: `String.split(s, ",") |> Enum.map(&String.trim/1)`.
