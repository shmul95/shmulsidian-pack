# Pure data + builder for the shmulsidian MCP config (mirrors rea-pack's
# reaMcpServers / mkReaMcpConfig). `vaultPath` must be a plain string, never a
# path literal, so evaluating this never copies the vault into the store.
{ lib }:
rec {
  shmulsidianMcpServers = { vaultMcp, vaultPath }: {
    mcpServers.shmulsidian = {
      command = "${vaultMcp}/bin/shmulsidian-mcp";
      args = [ ];
      env.PERSONAL_VAULT_PATH = vaultPath;
    };
  };

  mkShmulsidianMcpConfig = { pkgs, vaultMcp, vaultPath }:
    pkgs.writeText "shmulsidian-mcp.json"
      (builtins.toJSON (shmulsidianMcpServers { inherit vaultMcp vaultPath; }));
}
