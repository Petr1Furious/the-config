{
  caddy.proxies = [
    {
      host = "top-match.ru";
      target = "http://127.0.0.1:8090";
    }
  ];

  services.caddy.virtualHosts."www.top-match.ru".extraConfig = ''
    redir https://top-match.ru{uri} permanent
  '';
}
