#!/usr/bin/env escript
%% Lab app for the project gateway pattern. Three listeners:
%%   8443  HTTPS from the project's Envoy Gateway. Only the gateway's own client certificate
%%         (internal CA, CN in ALLOWED_GATEWAY_CNS) gets in. Reports the client the gateway
%%         identified (X-Client, set by the platform's route) and the verified Subject (XFCC).
%%   9443  raw TLS behind a TCPRoute. Reads Envoy's PROXY protocol v2 header (real client IP),
%%         then does the TLS handshake itself and checks issuer AND subject: ALLOWED_CLIENTS is
%%         "issuer CN|subject CN;..." taken from the client registry. Greets, then echoes lines.
%%   8080  plain HTTP health check.
-mode(compile).

main(_) ->
    {ok, _} = application:ensure_all_started(ssl),
    Common = [{certfile, "/tls/server/tls.crt"}, {keyfile, "/tls/server/tls.key"},
              {verify, verify_peer}, {fail_if_no_peer_cert, true},
              {versions, ['tlsv1.3', 'tlsv1.2']}],
    Https = [{cacertfile, "/tls/internal-ca/ca.crt"} | Common],
    Raw = [{cacerts, client_cas()} | Common],
    listen(8443, fun(S) -> https(S, Https) end),
    listen(9443, fun(S) -> raw(S, Raw) end),
    listen(8080, fun health/1),
    log("~s ready: https 8443, raw 9443, health 8080", [env("PROJECT")]),
    timer:sleep(infinity).

%% Every ca.crt under /tls/client-ca/<ca>/ (one trust-manager ConfigMap per client CA).
client_cas() ->
    [Der || F <- filelib:wildcard("/tls/client-ca/*/ca.crt"),
            {ok, Pem} <- [file:read_file(F)],
            {'Certificate', Der, not_encrypted} <- public_key:pem_decode(Pem)].

listen(Port, Handler) ->
    {ok, L} = gen_tcp:listen(Port, [binary, {active, false}, {reuseaddr, true},
                                    {packet, raw}, {backlog, 128}, {keepalive, true}]),
    spawn(fun() -> accept(L, Handler) end).

accept(L, Handler) ->
    {ok, S} = gen_tcp:accept(L),
    Pid = spawn(fun() -> receive go -> Handler(S) end end),
    ok = gen_tcp:controlling_process(S, Pid),
    Pid ! go,
    accept(L, Handler).

health(S) ->
    _ = gen_tcp:recv(S, 0, 2000),
    gen_tcp:send(S, <<"HTTP/1.1 200 OK\r\ncontent-length: 3\r\nconnection: close\r\n\r\nok\n">>),
    gen_tcp:close(S).

https(S, Opts) ->
    case ssl:handshake(S, Opts, 10000) of
        {ok, T} ->
            {_, Gw} = peer_names(T),
            case lists:member(Gw, string:tokens(env("ALLOWED_GATEWAY_CNS"), ",")) of
                true ->
                    {Req, Hdrs} = read_head(T, <<>>),
                    Client = proplists:get_value(<<"x-client">>, Hdrs, <<"-">>),
                    Xfcc = proplists:get_value(<<"x-forwarded-client-cert">>, Hdrs, <<"-">>),
                    log("https ok gateway=~s client=~s xfcc=~s ~s", [Gw, Client, Xfcc, Req]),
                    Body = iolist_to_binary(io_lib:format("project=~s gateway=~s client=~s subject=~s~n",
                                                          [env("PROJECT"), Gw, Client, Xfcc])),
                    ssl:send(T, [<<"HTTP/1.1 200 OK\r\ncontent-type: text/plain\r\n"
                                   "connection: close\r\ncontent-length: ">>,
                                 integer_to_binary(byte_size(Body)), <<"\r\n\r\n">>, Body]);
                false ->
                    log("https denied: caller CN ~s is not this project's gateway", [Gw])
            end,
            ssl:close(T);
        {error, R} ->
            log("https handshake failed: ~p", [R])
    end.

raw(S, Opts) ->
    case proxy_v2(S) of
        {ok, Src} ->
            case ssl:handshake(S, Opts, 10000) of
                {ok, T} ->
                    {Issuer, Cn} = peer_names(T),
                    case lists:member({Issuer, Cn}, allowed_clients()) of
                        true ->
                            log("raw accepted cn=~s issuer=~s src=~s", [Cn, Issuer, Src]),
                            ssl:send(T, io_lib:format("hello ~s, project ~s sees you as ~s~n",
                                                      [Cn, env("PROJECT"), Src])),
                            echo(T),
                            log("raw closed cn=~s src=~s", [Cn, Src]);
                        false ->
                            log("raw denied cn=~s issuer=~s src=~s", [Cn, Issuer, Src]),
                            ssl:send(T, <<"denied: client not registered for this project\n">>),
                            ssl:close(T)
                    end;
                {error, R} ->
                    log("raw handshake failed src=~s: ~p", [Src, R])
            end;
        {error, R} ->
            log("raw: no PROXY v2 header: ~p", [R]),
            gen_tcp:close(S)
    end.

allowed_clients() ->
    [list_to_tuple(string:split(E, "|")) || E <- string:tokens(env("ALLOWED_CLIENTS"), ";")].

echo(T) ->
    case ssl:recv(T, 0) of
        {ok, D} -> ssl:send(T, D), echo(T);
        {error, _} -> ok
    end.

%% PROXY protocol v2: 12-byte signature, version/command, family, address length.
proxy_v2(S) ->
    case gen_tcp:recv(S, 16, 5000) of
        {ok, <<13, 10, 13, 10, 0, 13, 10, 81, 85, 73, 84, 10, _VerCmd, Fam, Len:16>>} ->
            case recv_n(S, Len) of
                {ok, Addr} -> {ok, src(Fam, Addr)};
                E -> E
            end;
        {ok, Other} -> {error, {not_proxy_v2, Other}};
        E -> E
    end.

recv_n(_S, 0) -> {ok, <<>>};
recv_n(S, N) -> gen_tcp:recv(S, N, 5000).

src(16#11, <<A, B, C, D, _:32, Port:16, _/binary>>) ->
    lists:flatten(io_lib:format("~b.~b.~b.~b:~b", [A, B, C, D, Port]));
src(16#21, <<Ip:16/binary, _:16/binary, Port:16, _/binary>>) ->
    inet:ntoa(list_to_tuple([X || <<X:16>> <= Ip])) ++ ":" ++ integer_to_list(Port);
src(_, _) ->
    "unknown".

read_head(T, Acc) ->
    case binary:match(Acc, <<"\r\n\r\n">>) of
        nomatch ->
            {ok, D} = ssl:recv(T, 0, 10000),
            read_head(T, <<Acc/binary, D/binary>>);
        {P, _} ->
            [Req | Lines] = binary:split(binary:part(Acc, 0, P), <<"\r\n">>, [global]),
            {Req, [{string:lowercase(string:trim(K)), string:trim(V)}
                   || L <- Lines, [K, V] <- [binary:split(L, <<":">>)]]}
    end.

%% {issuer CN, subject CN} of the verified peer certificate. The lab compares issuer CNs; a
%% production check would compare the full issuer DN or the CA key identifier.
peer_names(T) ->
    {ok, Der} = ssl:peercert(T),
    {'OTPCertificate', Tbs, _, _} = public_key:pkix_decode_cert(Der, otp),
    {cn_of(element(5, Tbs)), cn_of(element(7, Tbs))}.

cn_of({rdnSequence, Rdns}) ->
    hd([cn(V) || Set <- Rdns, {'AttributeTypeAndValue', {2, 5, 4, 3}, V} <- Set] ++ [""]).

cn({utf8String, B}) -> binary_to_list(B);
cn({printableString, S}) -> S;
cn(B) when is_binary(B) -> binary_to_list(B);
cn(S) when is_list(S) -> S;
cn(_) -> "?".

env(Var) ->
    case os:getenv(Var) of
        false -> "";
        V -> V
    end.

log(Fmt, Args) ->
    Ts = calendar:system_time_to_rfc3339(erlang:system_time(millisecond), [{unit, millisecond}]),
    io:format("~s " ++ Fmt ++ "~n", [Ts | Args]).
