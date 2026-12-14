{ config, secrets, ... }:
{
  age.secrets.llm-api-key = {
    file = secrets + "/llm-api-key.age";
    owner = "petrtsopa";
  };

  home-manager.users.petrtsopa.opencode.apiKeyFile = config.age.secrets.llm-api-key.path;
}
