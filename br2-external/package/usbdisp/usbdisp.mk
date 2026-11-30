################################################################################
#
# usbdisp
#
# SPDX-License-Identifier: MIT
#
################################################################################

USBDISP_VERSION = 1.0
USBDISP_SITE = $(BR2_EXTERNAL_IPHONE7_PATH)/package/usbdisp/src
USBDISP_SITE_METHOD = local
USBDISP_LICENSE = MIT
USBDISP_LICENSE_FILES = LICENSE
USBDISP_DEPENDENCIES = jpeg-turbo

define USBDISP_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -O2 -static \
		-o $(@D)/usbdisp-recv $(@D)/usbdisp-recv.c \
		$(TARGET_LDFLAGS) -lturbojpeg -lm -lpthread
endef

define USBDISP_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/usbdisp-recv $(TARGET_DIR)/usr/bin/usbdisp-recv
endef

$(eval $(generic-package))
