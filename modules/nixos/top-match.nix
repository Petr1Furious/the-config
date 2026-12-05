{
  caddy.proxies = [
    {
      host = "top-match.ru";
      target = "http://127.0.0.1:8090";
    }
  ];
}
