FROM scratch

COPY yunyiradius /toughradius
COPY yunyiradius.yml /yunyiradius.yml
COPY public/portal/ /public/portal/
COPY public/user-portal/ /public/user-portal/

EXPOSE 1816/tcp 1812/udp 1813/udp 2083/tcp

ENTRYPOINT ["/toughradius", "-c", "/yunyiradius.yml"]
