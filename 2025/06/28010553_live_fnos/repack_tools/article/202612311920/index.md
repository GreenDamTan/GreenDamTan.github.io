# 使用docker打包可在内存中运行的飞牛fnOS系统镜像

# 前言

去年写[创建在可在内存中运行的飞牛fnOS系统镜像](../../../index.md)时用的飞牛版本是0.9.12\
这次把[打包用的脚本](https://github.com/GreenDamTan/GreenDamTan.github.io/tree/df5f53a3ed1095ee9a7c99d8b40c0091d6fdd0b0/2025/06/28010553_live_fnos/repack_tools)放到了docker中，直接拿飞牛的安装镜像打包即可

上次是在飞牛上打包的，装的也是0.9.12，所以有些文件我直接从正在运行的系统复制了过去

比如添加驱动那一步，我是这么写的

```shell
cp -rnv /lib/modules/`uname -r`/updates rootfs/lib/modules/`uname -r`/updates
```

在WSL中即使chroot到飞牛的rootfs里面，执行`uname -r`获取到的仍然是WSL的内核版本

这次直接使用`trimfs.tgz`中飞牛自带的内核及模块，在解压出来的rootfs中重新生成initramfs\
注意内核取自rootfs的`/boot`目录，安装镜像中用于引导安装程序的内核不要拿来用

本文以x86版本的飞牛1.2.1200为例

# 在WSL中打包

## 安装docker

我这里使用的是WSL2，发行版为Debian 12\
没有安装WSL的可以参考[微软的文档](https://learn.microsoft.com/zh-cn/windows/wsl/install)，以管理员身份打开PowerShell执行

```powershell
wsl --install -d Debian
```

进入Debian，直接在里面安装docker即可，不需要安装Docker Desktop

```shell
sudo apt update
sudo apt install docker.io
sudo service docker start
sudo docker pull makedie/fnos:repack-livecd-tools
```

## 打包

假设飞牛安装镜像位于

```text
D:\BaiduYunDownload\fnos_Mainland-PE_x86_1.2.1200_3312.iso
```

在WSL中对应的目录就是`/mnt/d/BaiduYunDownload`\
也可以直接在Windows中右键点击iso，选择复制文件地址，使用`wslpath`转换一下

以下操作将打包好的iso放在`D:\live`目录

```shell
iso=$(wslpath -u 'D:\BaiduYunDownload\fnos_Mainland-PE_x86_1.2.1200_3312.iso')
out=/mnt/d/live
mkdir -p "$out"
ls -lh "$iso"
```

我这里WSL装在C盘，剩余空间不够解压飞牛的rootfs，所以挂了个tmpfs到`/scratch`，在内存中打包

使用默认的docker卷打包，去掉下面命令中的`--tmpfs /scratch:exec,size=16g`即可\
给docker所在的盘预留16G左右的空间

```shell
sudo docker run --rm --network none --cap-add SYS_ADMIN --security-opt apparmor=unconfined --tmpfs /tmp:exec,size=512m --tmpfs /scratch:exec,size=16g -e INPUT_ISO="$iso" -v "$iso:/source.iso:ro" -v "$out:/output" makedie/fnos:repack-livecd-tools
```

终端回显可参考下图

![在WSL中提取飞牛安装镜像和配对内核](img/20261231193122.png)

如图所示，1.2.1200这个版本的飞牛使用的内核为`6.18.51.c1221-trim`

打包完成后，校验一下文件，顺便打开存放镜像的目录

```shell
cd "$out"
sha256sum -c fnos_Mainland-PE_x86_1.2.1200_3312-live.iso.sha256
explorer.exe .
```

正常情况下回显如下

```text
fnos_Mainland-PE_x86_1.2.1200_3312-live.iso: OK
```

# 直接在飞牛中打包

如果手上已经有一台飞牛，直接在应用中心安装docker即可\
以下操作均在飞牛的web界面中完成

## 创建项目

在文件管理中新建两个目录，一个用来存放docker-compose.yml，另一个用来存放iso\
我这里分别放在如下位置

![飞牛的项目路径和存放ISO的目录](img/compose-paths.png)

打开docker，点击`Compose`，选择`新增项目`\
项目名称我这里填的`livefnos`，路径选择上图中的livefnos目录

点击`创建docker-compose.yml`，根据安装镜像是否已下载，选择以下任意一份配置填入

## 直接从飞牛官网下载并打包

```yaml
services:
  repack:
    image: makedie/fnos:repack-livecd-tools
    environment:
      INPUT_ISO: "这里换成飞牛安装镜像的完整下载地址"
      DOWNLOAD_THREADS: "8"
    volumes:
      - /vol1/1000/download:/output
    cap_add: [SYS_ADMIN]
    security_opt: [apparmor:unconfined]
    tmpfs:
      - /tmp:exec,size=512m
    restart: "no"
```

在[飞牛官网](https://www.fnnas.com/download)点击下载x86版本的安装镜像\
待浏览器开始下载后，在下载列表中复制下载链接，填入上面的`INPUT_ISO`中，浏览器里面那个下载任务就可以取消了

右键点击之前创建的download目录，在详细信息中复制原始路径，替换掉上面的`/vol1/1000/download`

这里使用aria2下载，默认最多使用8个连接\
下载完成后原版安装镜像也会保留在download目录中

飞牛下载地址后面有一大串用于防刷的参数，复制的时候记得一起复制过来\
下次打包即使这部分内容变了，只要download目录中有同名的iso，就不会重复下载

## 使用已下载的安装镜像打包

以安装镜像已存放在飞牛的`/vol1/1000/download`目录下为例，配置如下

```yaml
services:
  repack:
    image: makedie/fnos:repack-livecd-tools
    environment:
      INPUT_ISO: &iso "/vol1/1000/download/fnos_Mainland-PE_x86_1.2.1200_3312.iso"
    volumes:
      - /vol1/1000/download:/output
      - type: bind
        source: *iso
        target: /source.iso
        read_only: true
        bind:
          create_host_path: false
    network_mode: none
    cap_add: [SYS_ADMIN]
    security_opt: [apparmor:unconfined]
    tmpfs:
      - /tmp:exec,size=512m
    restart: "no"
```

`INPUT_ISO`处填写安装镜像的完整路径，`volumes`中挂载到`/output`的目录用于存放打包好的镜像\
安装镜像和打包好的镜像可以放在同一个目录下

## 查看运行日志

勾选`创建项目后立即启动`，点击确定\
在容器列表中找到刚刚创建的容器，查看运行日志

之前在飞牛上测试的时候，打包到这里就停了

```log
live-boot: core filesystems dm-verity devices utils udev blockdev dns.
umount: /scratch/.fnos-repack.XIbDtmi8/root/sys: target is busy.
```

生成initramfs后，需要卸载之前挂载到rootfs中的sys目录\
这里改用`umount -R`将子挂载点一并卸载后，打包正常

正常打包完成后容器会自行退出，最后几行回显可参考下图

![打包完成时的终端回显](img/packed.png)

此时打开download目录可以看到如下三个文件

```text
fnos_Mainland-PE_x86_1.2.1200_3312.iso
fnos_Mainland-PE_x86_1.2.1200_3312-live.iso
fnos_Mainland-PE_x86_1.2.1200_3312-live.iso.sha256
```

其中`fnos_Mainland-PE_x86_1.2.1200_3312-live.iso`就是打包好的镜像

# 引导测试

## 使用ventoy引导

将打包好的iso复制到装有ventoy的U盘中\
本次测试使用QEMU，给虚拟机分配了8G内存，挂了个4G的虚拟U盘

![在ventoy中选择带-live的镜像](img/20261231193445.png)

之前在[完全不插存储设备也可以使用飞牛OS系统](../../../../../08/26114552_live_fnos_usage/index.md)中，特地让大家选择下图中的第二项

![Boot in normal mode](img/20261231193446.png)

这次使用ventoy 1.1.12，直接选择第一项`Boot in normal mode`就能正常引导了

## 选择引导项

![飞牛的引导菜单](img/20261231193451.png)

这次传统BIOS及EFI引导均使用grub，两者共用一份grub.cfg

菜单上方第二行是打包器的构建时间，和容器运行日志第一行对应\
也可以直接用7z打开iso，查看`boot/grub/repack-build.txt`

默认等待5秒后使用第一项引导，按需从U盘读取数据\
第三项`FNOS Live toRam`会将filesystem.squashfs完整复制到内存中\
第二项及第四项分别对应以上两项的DEBUG模式

## 修改内核启动参数

上次演示开启Intel IOMMU的时候，需要按e编辑启动项，手动添加`intel_iommu=on`，然后按F10引导

这次选择最后一项`Advanced Settings`，回车

![高级设置的分类](img/20261231193452.png)

进入`PCIe / IOMMU / IRQ`，使用上下键移动到第17项，按回车

![勾选Intel IOMMU ON](img/20261231193455.png)

可以看到下方的Active后面已经有了`intel_iommu=on`\
再按一次回车就可以取消勾选

之前默认加上的`pcie_aspm=off`、`intremap=off`等参数也移到这里了，默认均不勾选

需要修改i915的`enable_guc`参数的，可以在`Display / Intel i915`中进行设置\
0禁用，1开启GuC提交，2加载HuC，3两者都开，保持Default则不传入该参数

按两次Esc返回主菜单

![带上刚才选好的参数启动FNOS Live toRam](img/20261231193457.png)

如图所示，第五项后面显示了刚刚添加的参数\
前四个启动项共用这份配置，重启后恢复默认

## 等待系统启动

本次选择第三项`FNOS Live toRam`，稍等片刻可以看到如下进度

![正在将filesystem.squashfs复制到内存](img/20261231193723.png)

我这里光复制这个2G多的文件就用了两分多钟\
使用第一项引导就没有这一步，但引导完成后也不能拔掉U盘

![飞牛fnOS 1.2.1200获取到IP地址](img/20261231194014.png)

至此飞牛已经正常启动并获取到IP地址，这次选择了toRam，可以把U盘拔了

同上次一样，SSH用户名及密码均为root，PostgreSQL也开放了IPv4免密访问，仅在隔离的测试网络中使用

后续操作直接接着看[之前那篇文章的使用部分](../../../../../08/26114552_live_fnos_usage/index.md#使用)即可
