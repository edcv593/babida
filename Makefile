# 巴比达/神卓互联 内网穿透 客户端 —— 容器构建辅助

IMAGE      ?= ghcr.io/changeme/babida
VERSION    ?= 9.4.1
PLATFORM   ?= linux/amd64
LOCAL_TAG  ?= babida:$(VERSION)

.PHONY: help check build build-offline run up down logs restart push export load clean

help:
	@echo "make check          检查官方下载地址是否可用"
	@echo "make build          构建镜像（默认 x86_64，版本 $(VERSION)）"
	@echo "make build-offline  用 bin/shenzhuo 本地二进制构建"
	@echo "make run            直接 docker run 试跑（需要 .env）"
	@echo "make up / down      用 docker compose 起停"
	@echo "make push           构建并推送到 \$$IMAGE（需先 docker login）"
	@echo "make export         导出镜像 tar.gz 到 dist/（离线搬到 NAS）"
	@echo "make load           从 dist/ 导入镜像"

check:
	@curl -sSIL --max-time 60 \
		https://download.shenzhuohl.com/down/chuantou/linux/$(VERSION)/x86_64/shenzhuo \
		| grep -Ei '^(HTTP/|content-length)' || true

build:
	docker build --platform $(PLATFORM) \
		--build-arg SHENZHUO_VERSION=$(VERSION) \
		-t $(LOCAL_TAG) .

build-offline:
	docker build -f Dockerfile.offline \
		--build-arg SHENZHUO_VERSION=$(VERSION) \
		-t $(LOCAL_TAG) .

run:
	docker run --rm -it --network host --env-file .env $(LOCAL_TAG)

up:
	docker compose up -d
	docker compose logs -f --tail=50

down:
	docker compose down

logs:
	docker compose logs -f --tail=100

restart:
	docker compose restart

push:
	docker tag $(LOCAL_TAG) $(IMAGE):$(VERSION)
	docker tag $(LOCAL_TAG) $(IMAGE):latest
	docker push $(IMAGE):$(VERSION)
	docker push $(IMAGE):latest

export:
	mkdir -p dist
	docker save $(LOCAL_TAG) | gzip -9 > dist/babida-$(VERSION).tar.gz
	@echo "已导出 dist/babida-$(VERSION).tar.gz"

load:
	gunzip -c dist/babida-$(VERSION).tar.gz | docker load

clean:
	-rm -rf dist
