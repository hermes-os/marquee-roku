"""Session setup: an isolated network with two real minidlna servers.

The tests multicast SSDP searches and run media servers, so they must never
touch a real network: tools/gate.sh runs pytest inside a fresh user+network
namespace (unshare -rn) and this file refuses to run anywhere else.
"""
import os
import subprocess

import pytest

from fixture import MiniDLNA, air_spec, build_tree, imac_spec, make_samples
from mock_api import MockApi

IFACE = "mq0"
IP = "10.77.0.1"
# A Tailscale address (CGNAT range): the remote media server tests reach a
# /api/v1 server there, as a Roku away from home does through a subnet router.
TAILSCALE_IP = "100.101.102.103"


def _interfaces() -> set:
    # /proc/net/dev belongs to this network namespace (/sys may not)
    with open("/proc/net/dev") as f:
        return {line.split(":")[0].strip() for line in f.readlines()[2:]}


def _isolated() -> bool:
    return os.getuid() == 0 and _interfaces() <= {"lo", IFACE}


def _network() -> None:
    if IFACE in _interfaces():
        return
    for cmd in (
        f"ip link set lo up",
        f"ip link add {IFACE} type dummy",
        f"ip addr add {IP}/24 dev {IFACE}",
        f"ip addr add {TAILSCALE_IP}/32 dev {IFACE}",
        f"ip link set {IFACE} multicast on",
        f"ip link set {IFACE} up",
        f"ip route add 239.0.0.0/8 dev {IFACE}",
    ):
        subprocess.run(cmd.split(), check=True)


def pytest_configure(config):
    if not _isolated():
        pytest.exit("run the tests through tools/gate.sh (they need a private network namespace)", returncode=2)
    _network()


@pytest.fixture(scope="session")
def workdir(tmp_path_factory):
    return str(tmp_path_factory.mktemp("marquee"))


@pytest.fixture(scope="session")
def samples(workdir):
    return make_samples(os.path.join(workdir, "samples"))


def _serve(workdir, samples, label, spec, port, uuid):
    media = os.path.join(workdir, label, "media")
    build_tree(media, spec, samples)
    srv = MiniDLNA(os.path.join(workdir, label), media, f"Fixture {label}", port, uuid, IFACE)
    srv.spec = spec
    srv.media = media
    srv.start(IP)
    return srv


@pytest.fixture(scope="session")
def imac(workdir, samples):
    srv = _serve(workdir, samples, "iMac", imac_spec(), 8200, "4d696e69-444c-164e-9d41-000000000001")
    yield srv
    srv.stop()


@pytest.fixture(scope="session")
def air(workdir, samples):
    srv = _serve(workdir, samples, "Air", air_spec(), 8201, "4d696e69-444c-164e-9d41-000000000002")
    yield srv
    srv.stop()


@pytest.fixture(scope="session")
def tape_api(imac):
    """Tape Machine's /api/v1 over the iMac's library, at a Tailscale address."""
    api = MockApi(TAILSCALE_IP, 8420, imac.media, imac.spec, dialect="tape", name="Tape Machine").start()
    yield api
    api.stop()


@pytest.fixture(scope="session")
def marquee_api(imac):
    """Marquee's own media server over the same library, through a tunnel."""
    api = MockApi(TAILSCALE_IP, 8421, imac.media, imac.spec, dialect="marquee", name="Living Room").start()
    yield api
    api.stop()
