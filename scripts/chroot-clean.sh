# remove #livecd stuff
### if unsquashfs from  clean out items from  test chroot/s
sed -i '/bindist livecd/d' "${DESTDIR}"/etc/portage/make.conf
chroot "${DESTDIR}" emerge --rage-clean app-misc/livecd-tools pentoo/pentoo-livecd pentoo/pentoo-installer app-admin/pwgen sys-apps/hwsetup sys-apps/hwdata-gentoo x11-misc/mkxf86config net-dialup/mingetty wmctrl
rm -f "${DESTDIR}/home/pentoo/Desktop/networkmanager.desktop"
rm -f "${DESTDIR}/home/pentoo/Desktop/pentoo-installer.desktop"
rm -f "${DESTDIR}/home/pentoo/Desktop/toggle_hidpi.desktop"
