# A real grpc-core client. Run `elixir repro.exs --serve` first, then:
#   pip install grpcio && python3 client.py
import grpc

channel = grpc.insecure_channel("localhost:50099")
say_hello = channel.unary_unary(
    "/helloworld.Greeter/SayHello",
    request_serializer=lambda raw: raw,
    response_deserializer=lambda raw: raw,
)
request = b"\x0a\x04gzip"  # HelloRequest{name: "gzip"}

for name, compression in [("no compression", grpc.Compression.NoCompression), ("gzip", grpc.Compression.Gzip)]:
    try:
        say_hello(request, compression=compression, timeout=5)
        print(f"{name}: OK")
    except grpc.RpcError as error:
        print(f"{name}: {error.code().name}: {error.details()}")
