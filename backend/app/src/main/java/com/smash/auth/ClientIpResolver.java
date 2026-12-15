package com.smash.auth;

import jakarta.servlet.http.HttpServletRequest;

import java.net.InetAddress;
import java.net.UnknownHostException;
import java.util.regex.Pattern;

/**
 * 요청한 사람의 IP를 구한다 (가입 시도 제한의 IP 기준용).
 *
 * - 서버에 바로 들어온 연결의 주소([HttpServletRequest#getRemoteAddr])가 공인 주소이면 그것을 쓴다. 이때 X-Forwarded-For는 보지 않는다
 *   (요청자가 마음대로 쓸 수 있는 헤더라서)
 * - 연결한 쪽이 같은 서버나 사설망의 프록시(Nginx 등)이면, 그 프록시가 X-Forwarded-For 맨 **끝**에 붙인 값을 쓴다.
 *   맨 앞 값들은 요청자가 위조할 수 있지만 끝 값은 우리 프록시가 본 연결 주소이다 (프록시가 `$proxy_add_x_forwarded_for`처럼 덧붙일 때)
 * - 구한 주소가 여전히 이 서버 자신이나 사설망 주소이면(프록시가 헤더를 안 붙이는 경우) 요청자를 알 수 없다고 보고 null을 돌려준다
 *   (모든 사람이 같은 주소로 보이면 한 사람의 실패가 모두를 막기 때문)
 */
public final class ClientIpResolver {

    private static final Pattern IPV4 = Pattern.compile("^(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})$");
    private static final Pattern IPV6_CHARS = Pattern.compile("^[0-9a-fA-F:.]+$");

    private ClientIpResolver() {}

    /** 요청자의 IP. 알 수 없으면 null */
    public static String resolve(HttpServletRequest request) {
        return resolve(request.getRemoteAddr(), request.getHeader("X-Forwarded-For"));
    }

    static String resolve(String remoteAddr, String forwardedFor) {
        InetAddress remote = parse(remoteAddr);
        if (remote == null) return null;
        InetAddress client = remote;
        if (isInternal(remote) && forwardedFor != null && !forwardedFor.isBlank()) {
            String[] parts = forwardedFor.split(",");
            InetAddress last = parse(parts[parts.length - 1].trim());
            if (last != null) client = last;
        }
        return isInternal(client) ? null : client.getHostAddress();
    }

    private static boolean isInternal(InetAddress a) {
        return a.isLoopbackAddress() || a.isSiteLocalAddress() || a.isLinkLocalAddress() || a.isAnyLocalAddress();
    }

    /** 숫자 주소 글자만 해석한다 (이름 조회를 하지 않는다). 모양이 틀리면 null */
    private static InetAddress parse(String text) {
        if (text == null) return null;
        String s = text.trim();
        try {
            var m = IPV4.matcher(s);
            if (m.matches()) {
                for (int i = 1; i <= 4; i++) {
                    if (Integer.parseInt(m.group(i)) > 255) return null;
                }
                return InetAddress.getByName(s);
            }
            if (s.contains(":") && IPV6_CHARS.matcher(s).matches()) {
                return InetAddress.getByName(s);
            }
        } catch (UnknownHostException | NumberFormatException e) {
            return null;
        }
        return null;
    }
}
