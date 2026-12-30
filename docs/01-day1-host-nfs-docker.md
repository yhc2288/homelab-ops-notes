# Day 1：宿主机初始化、Docker与NFS共享存储交付

## 1. 背景与目标

本实验旨在模拟企业服务器组给研发部门交付基础测试环境的流程。由于当前 Windows 宿主机开启了 WSL/VBS，占用了 AMD-V 虚拟化权限，导致 VMware 无法透传嵌套 KVM。因此改用更轻量的 **Docker 容器 + NFS 共享存储** 方案，跑通“资源规划 → 存储准备 → 容器交付 → 验证”闭环。

## 2. 基础环境检查

```
uname -a
lsblk
df -h
```

结果摘要：

- 主机名：`ops-homelab`
- 内核：`Linux 5.15.0-208-generic x86_64`
- 磁盘：`/dev/sda` 60G，LVM 根目录逻辑卷 29G（另有约29G未分配，留作后续扩容变更实验）
- 根目录使用率约27%，剩余20G可用

## 3. Docker 安装与配置

### 安装与启动

```
sudo apt update && sudo apt upgrade -y
sudo apt install -y docker.io
sudo systemctl enable --now docker
sudo usermod -aG docker $USER
newgrp docker
```

### 镜像加速配置

直连 Docker Hub 拉取镜像时报 `connection reset by peer`，通过配置国内镜像加速器解决：

bash

```
sudo mkdir -p /etc/docker
sudo tee /etc/docker/daemon.json <<-'EOF'
{
  "registry-mirrors": [
    "https://docker.m.daocloud.io",
    "https://docker.1panel.live"
  ]
}
EOF
sudo systemctl daemon-reload
sudo systemctl restart docker
docker info | grep -A 2 "Registry Mirrors"
```

### 验证

```
docker --version
docker run hello-world
```

输出 `Hello from Docker!`，说明客户端、守护进程、镜像拉取、容器运行链路正常。

## 4. NFS 共享存储配置与验证

### 服务端配置

```
sudo apt install -y nfs-kernel-server
sudo mkdir -p /srv/nfs/share
sudo chown nobody:nogroup /srv/nfs/share
echo "/srv/nfs/share *(rw,sync,no_subtree_check)" | sudo tee -a /etc/exports
sudo exportfs -ra
sudo systemctl enable --now nfs-kernel-server
sudo exportfs -v
```

输出：

```
/srv/nfs/share <world>(sync,wdelay,hide,no_subtree_check,sec=sys,rw,secure,root_squash,no_all_squash)
```

说明导出成功。`root_squash` 默认开启，客户端 root 会被映射为 nobody，因此目录属主设为 `nobody:nogroup` 以保证可写。

### 本机挂载与读写验证

```
sudo mkdir -p /mnt/nfs-test
sudo mount -t nfs 127.0.0.1:/srv/nfs/share /mnt/nfs-test
df -h | grep nfs
sudo sh -c 'echo "nfs test ok" > /mnt/nfs-test/testfile'
cat /mnt/nfs-test/testfile
ls -l /mnt/nfs-test
```

结果：文件属主 `nobody:nogroup`，内容为 `nfs test ok`，读写正常。

## 5. 资源交付脚本与容器验证

编写 `scripts/create_env.sh`：

```
#!/bin/bash
NAME=${1:-test-env}
IMAGE=${2:-ubuntu:22.04}
PORT=${3:-2222}

docker run -d --name "$NAME" \
  -p "${PORT}:22" \
  -v /srv/nfs/share:/mnt/share \
  --restart unless-stopped \
  "$IMAGE" sleep infinity

echo "Container $NAME created. Exec: docker exec -it $NAME bash"
```

执行：

```
chmod +x scripts/create_env.sh
./scripts/create_env.sh dev-env1 ubuntu:22.04 2222
docker ps
```

容器 `dev-env1` 运行成功，端口 2222 映射，NFS 目录挂载到容器 `/mnt/share`。

### 容器内验证共享存储

```
docker exec -it dev-env1 bash
ls -l /mnt/share
cat /mnt/share/testfile
exit
```

预期/实际输出 `nfs test ok`，证明容器能访问宿主机 NFS 导出的共享存储，交付闭环成立。

## 6. 面试要点/设计取舍

- 为什么换 Docker：宿主机 WSL/VBS 占用 AMD-V，VMware 无法嵌套 KVM，改用容器化隔离交付，更轻量，流程同样完整。
- 容器 vs 虚拟机：共享内核、启动快、资源开销小 vs 独立内核、隔离强、开销大。
- NFS 排错思路：检查 `/etc/exports`、`exportfs -v`、防火墙、客户端 uid/gid、`root_squash` 影响。
- 交付脚本化的价值：减少人为错误、可重复、参数化、便于审计。





## 第一 KVM 虚拟化、创建 qcow2 虚拟机、资源交付问题

> 任务：部署虚拟机
>
> 型号：22
>
> 规格：
>
> 开启虚拟化 Intel VT-x/EPT 或 AMD-V/RVI （允许在虚拟机里面开启虚拟机）

### 问题

1. 平台不支持虚拟化

   1. 解决：可能是主机开启了WLS占用了，**WSL 底层依赖 Hyper-V/虚拟机平台，会抢占 Windows 的硬件虚拟化权限，导致 VMware 无法把 AMD-V/RVI 透传给虚拟机。**

   2. ~~~shell
      bcdedit /set hypervisorlaunchtype off
      ~~~

   3. 暂时关掉WLS

   4. 打开 **控制面板 → 程序 → 启用或关闭 Windows 功能**。

      取消勾选：**虚拟机平台**、**Windows 虚拟机监控程序平台**、**Hyper-V**（如果有）

   >不太行，直接换种方式改成使用docker

   ### 命令

   > 确认环境

   ```
   uname -a 查看系统内核和架构信息。
   lsblk  查看磁盘和分区结构（块设备列表）。
   df -h 查看文件系统磁盘使用情况（人类可读格式）。

   ```

   ​

   # 虚拟机部署翻译成人话

   ### 第一步：为什么要建一个“共享大仓库”？（NFS 共享存储）

   ​	研发部门好几台电脑要一起看同一份测试文件，不能各存各的。所以你先在主机上划出一块地方当公共仓库，这就叫 **NFS**。

   ​	但建仓库有个坑：Linux 为了安全，规定外人（比如容器）用管理员身份进来时，会被自动降级成“临时工”（叫 `nobody`）。如果你不给仓库设置好权限，临时工连门都进不去。所以你专门把仓库的归属也给了这个“临时工”（`chown nobody:nogroup`），并且贴了一张告示牌（`/etc/exports`），上面写着：允许所有人读写（`rw`）、必须写完才算数（`sync`）。

   ~~~java
   建出仓库目录 /srv/nfs/share，并让“临时工 nobody”也能用，避免后面容器读写时因权限被卡。
   echo "/srv/nfs/share *(rw,sync,no_subtree_check)" | sudo tee -a /etc/exports

   贴告示牌：允许任意客户端访问，可读写、同步落盘、关闭子树检查。
   sudo exportfs -ra
   sudo systemctl enable --now nfs-kernel-server
   sudo exportfs -v
   ~~~

   ​

   ​	为了确认仓库真能用，你自己先试了一下，往里面塞了张纸条写着 `nfs test ok`。你拿出来看了一眼，成功了。**这说明仓库本身没毛病，接下来才能放心交给别人用。**

   ~~~java
   把刚建的仓库挂到自己一个测试挂载点，确认网络文件系统真的能挂上。

   sudo mkdir -p /mnt/nfs-test
   sudo mount -t nfs 127.0.0.1:/srv/nfs/share /mnt/nfs-test
   df -h | grep nfs

   往仓库写一张“纸条”，再读出来。看到 nfs test ok 且文件属主是 nobody:nogroup，就证明存储交付的底子没问题。

   sudo touch /mnt/nfs-test/testfile
   sudo sh -c 'echo "nfs test ok" > /mnt/nfs-test/testfile'
   cat /mnt/nfs-test/testfile
   ls -l /mnt/nfs-test

   ~~~

   ### 第二步：为什么要写个“自动分房脚本”？（`create_env.sh`）

   仓库建好了，现在得给研发分测试用的“屋子”。屋子其实就是 Docker 容器。

   如果你每次手动敲一长串命令建屋子，不仅累，还容易忘开窗户（端口）或者忘配仓库钥匙。所以你写了一个自动脚本。这个脚本的逻辑很简单：

   1. 问你要建几号房（容器名）、用什么装修模板（Ubuntu 镜像）、留哪个门牌号（端口 2222）。
   2. 自动建房，并强制把第一步建好的那个公共仓库，直接接进这间屋子的 `/mnt/share` 房间里。
   3. 加个保险：如果屋子塌了，自动重建（`--restart unless-stopped`）。
   4. 最后让屋子一直处于待命状态（`sleep infinity`），别刚建好就自己关了。

   ~~~java
   cat > scripts/create_env.sh <<'EOF'
   #!/bin/bash
   NAME=${1:-test-env}
   IMAGE=${2:-ubuntu:22.04}
   PORT=${3:-2222}

   docker run -d --name "$NAME" \
     -p "${PORT}:22" \
     -v /srv/nfs/share:/mnt/share \
     --restart unless-stopped \
     "$IMAGE" sleep infinity

   echo "Container $NAME created. Exec: docker exec -it $NAME bash"
   EOF
   chmod +x scripts/create_env.sh

   接收容器名、镜像名、端口号参数；
   后台跑容器；
   把第一步的仓库 /srv/nfs/share 接到容器里的 /mnt/share；
   容器挂了自动重启；
   让它一直待命，方便进去操作。
   ~~~

   ~~~java
   运行脚本，自动建出叫 dev-env1 的容器，并把端口 2222 留给它。docker ps 看到状态是 Up，说明屋子建好并开门了。
   ./scripts/create_env.sh dev-env1 ubuntu:22.04 2222
   docker ps
   ~~~

   ### 第三步：为什么跑完脚本还要进屋子看一眼？

   你运行了脚本，建出了叫 `dev-env1` 的屋子。看到它状态是 `Up`（运行中），只证明“屋子建起来了”。

   但还没证明**屋子里的研发能不能看到第一步仓库里的纸条**。所以接下来那一步（进容器看 `/mnt/share/testfile`）非常关键：如果进去能看到 `nfs test ok`，就说明“屋子”和“仓库”真连上了。整个给研发交付环境的流程才算真正圆满。

   ~~~java
   进入这间刚分给研发的“屋子”。
   docker exec -it dev-env1 bash

   在屋子里看 /mnt/share，如果能读到之前写的 nfs test ok，就证明：
   仓库建好了（NFS 正常）；
   屋子分出去了（容器交付正常）；
   屋子和仓库连起来了（挂载正常）。
   ls -l /mnt/share
   cat /mnt/share/testfile
   exit
   ~~~

   ​

   ​

   ​

   ​

   ​

   ​

   ​

