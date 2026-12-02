# Run: elixir repro.exs
#
# Shows that grpc_server 1.1.0 fails a gzip call when the client writes
# "identity, deflate, gzip" (with spaces) in the grpc-accept-encoding header.
# Python, C++ and Ruby clients write it that way.

Mix.install([
  {:grpc_server, "1.1.0"},
  {:protobuf, "~> 0.16"},
  {:gun, "~> 2.4"}
])

defmodule Helloworld.HelloRequest do
  use Protobuf, syntax: :proto3
  field :name, 1, type: :string
end

defmodule Helloworld.HelloReply do
  use Protobuf, syntax: :proto3
  field :message, 1, type: :string
end

defmodule Helloworld.Greeter.Service do
  use GRPC.Service, name: "helloworld.Greeter"
  rpc :SayHello, Helloworld.HelloRequest, Helloworld.HelloReply
end

defmodule Greeter.Server do
  use GRPC.Server,
    service: Helloworld.Greeter.Service,
    compressors: [GRPC.Compressor.Gzip]

  def say_hello(request, stream) do
    # Compress the reply. Without this the reply goes out uncompressed and the
    # check that fails is never reached.
    GRPC.Server.set_compressor(stream, GRPC.Compressor.Gzip)

    %Helloworld.HelloReply{message: "Hello #{request.name}"}
  end
end

defmodule Greeter.Endpoint do
  use GRPC.Endpoint
  run Greeter.Server
end

defmodule Repro do
  @port 50_099

  def call(accept_encoding) do
    {:ok, conn} = :gun.open(~c"127.0.0.1", @port, %{protocols: [:http2]})
    {:ok, :http2} = :gun.await_up(conn)

    packed = :zlib.gzip(Helloworld.HelloRequest.encode(%Helloworld.HelloRequest{name: "gzip"}))

    headers = [
      {"content-type", "application/grpc+proto"},
      {"te", "trailers"},
      {"grpc-encoding", "gzip"},
      {"grpc-accept-encoding", accept_encoding}
    ]

    body = <<1, byte_size(packed)::32, packed::binary>>
    stream = :gun.post(conn, "/helloworld.Greeter/SayHello", headers, body)
    result = read(conn, stream, %{})
    :gun.close(conn)
    result
  end

  defp read(conn, stream, seen) do
    case :gun.await(conn, stream, 5_000) do
      {:response, :fin, _status, headers} -> Map.merge(seen, Map.new(headers))
      {:response, :nofin, _status, headers} -> read(conn, stream, Map.merge(seen, Map.new(headers)))
      {:data, :fin, _data} -> seen
      {:data, :nofin, _data} -> read(conn, stream, seen)
      {:trailers, trailers} -> Map.merge(seen, Map.new(trailers))
    end
  end

  def run do
    Logger.configure(level: :warning)

    {:ok, _supervisor} =
      Supervisor.start_link(
        [{GRPC.Server.Supervisor, endpoint: Greeter.Endpoint, port: @port, start_server: true}],
        strategy: :one_for_one
      )

    if "--serve" in System.argv() do
      IO.puts("Serving on localhost:#{@port}. Try: python3 client.py")
      Process.sleep(:infinity)
    end

    without_spaces = call("identity,deflate,gzip")
    with_spaces = call("identity, deflate, gzip")

    IO.puts("""

    The same gzip call, sent twice. Only the spaces in one header differ.

    1. grpc-accept-encoding: identity,deflate,gzip
       #{describe(without_spaces)}

    2. grpc-accept-encoding: identity, deflate, gzip
       #{describe(with_spaces)}

    #{if with_spaces["grpc-status"] == "0", do: "Bug not reproduced: both calls worked.", else: "Bug reproduced: call 2 fails only because of the spaces."}
    """)
  end

  defp describe(%{"grpc-status" => "0"}), do: "OK"

  defp describe(reply),
    do: "FAILED (grpc-status #{reply["grpc-status"]}): #{URI.decode(reply["grpc-message"] || "")}"
end

Repro.run()
