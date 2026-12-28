"""Prometheus metrics endpoint tests."""

from fastapi.testclient import TestClient
from prometheus_client.parser import text_string_to_metric_families

MetricSample = tuple[str, dict[str, str], float]


def _parse_metrics(text: str) -> list[MetricSample]:
    """Flatten the Prometheus exposition text into individual samples."""
    samples: list[MetricSample] = []
    for family in text_string_to_metric_families(text):
        for sample in family.samples:
            samples.append((sample.name, dict(sample.labels), sample.value))
    return samples


def _sample_value(samples: list[MetricSample], name: str, labels: dict[str, str]) -> float | None:
    """Return the value of the sample matching ``name`` and ``labels``, if present."""
    for sample_name, sample_labels, value in samples:
        if sample_name == name and sample_labels == labels:
            return value
    return None


def test_metrics_endpoint_exposes_expected_families(client: TestClient) -> None:
    # Counter and histogram families only appear once a request is recorded.
    assert client.get("/").status_code == 200

    response = client.get("/metrics")

    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/plain")
    assert "http_requests_total" in response.text
    assert "http_request_duration_seconds_count" in response.text
    assert "http_requests_inprogress" in response.text


def test_request_counter_increments_for_service_info(client: TestClient) -> None:
    labels = {"handler": "/", "method": "GET", "status": "2xx"}
    baseline = _sample_value(
        _parse_metrics(client.get("/metrics").text), "http_requests_total", labels
    )
    baseline = baseline or 0.0

    assert client.get("/").status_code == 200

    after = _sample_value(
        _parse_metrics(client.get("/metrics").text), "http_requests_total", labels
    )
    assert after is not None
    assert after > baseline


def test_excluded_handlers_are_not_instrumented(client: TestClient) -> None:
    excluded = {"/metrics", "/api/health/live", "/api/health/ready"}
    for path in sorted(excluded):
        assert client.get(path).status_code == 200

    samples = _parse_metrics(client.get("/metrics").text)
    handlers = {
        labels["handler"]
        for name, labels, _ in samples
        if name == "http_requests_total" and "handler" in labels
    }
    assert handlers.isdisjoint(excluded)


def test_duration_histogram_tracks_service_info(client: TestClient) -> None:
    assert client.get("/").status_code == 200

    samples = _parse_metrics(client.get("/metrics").text)
    count = _sample_value(
        samples,
        "http_request_duration_seconds_count",
        {"handler": "/", "method": "GET"},
    )
    assert count is not None
    assert count > 0
