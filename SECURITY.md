# Security

Ops treats the user, the machine and the editor as trusted. The repository, its config, its prose
and the network are not.

## Remote Neovim

The supported remote path is **SSH port forwarding** to a Neovim that listens on loopback on the
remote host:

```
ssh -L 6666:127.0.0.1:6666 user@host
```

Then connect the app to `127.0.0.1:6666` as usual. Binding Neovim (or `:NvimosServe`) to a
non-loopback address opens an unencrypted msgpack-RPC port: anyone on the path can read buffers and
run Lua. The relay refuses that bind unless called with `:NvimosServe!`; the app marks a
non-loopback connection `remote, unencrypted` and does not save it in Recent.

A token on `nvimos.attach` does **not** protect the session. Neovim answers every client on that
address with its full API, including `nvim_exec_lua`. Only the bind address and the transport
(SSH) do.

See also Help → Security.
