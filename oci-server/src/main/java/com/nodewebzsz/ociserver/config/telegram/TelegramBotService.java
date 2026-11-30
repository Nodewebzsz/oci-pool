package com.nodewebzsz.ociserver.config.telegram;

import com.nodewebzsz.dao.entity.TelegramUser;
import com.nodewebzsz.ociserver.pojo.request.TelegramConfig;
import com.nodewebzsz.ociserver.service.impl.system.SystemConfigService;
import lombok.extern.slf4j.Slf4j;
import org.apache.commons.lang3.StringUtils;
import org.springframework.beans.factory.InitializingBean;
import org.springframework.context.ApplicationContext;
import org.springframework.stereotype.Service;
import org.telegram.telegrambots.bots.DefaultBotOptions;
import org.telegram.telegrambots.meta.TelegramBotsApi;
import org.telegram.telegrambots.updatesreceivers.DefaultBotSession;

import javax.annotation.Resource;

@Service
@Slf4j
public class TelegramBotService implements InitializingBean {

    @Resource
    private SystemConfigService systemConfigService;

    @Resource
    private TelegramUserService telegramUserService;

    @Resource
    private TelegramBotConfig telegramBotConfig;

    @Resource
    private ApplicationContext applicationContext;

    private TelegramBotCus telegramBot;

    private TelegramBotsApi botsApi;
    private boolean isBotRegistered = false;

    // 重试相关参数
    private int maxRetryAttempts = 3;
    private int currentRetryCount = 0;
    private long retryIntervalMs = 30000;

    public DefaultBotSession getBotSession() {
        return telegramBotConfig.getBotSession();
    }

    /**
     * 启动/重启机器人（统一委托给 TelegramBotConfig，确保使用最新代理与单实例运行）
     */
    public synchronized boolean startBot() {
        try {
            TelegramConfig telegramConfig = systemConfigService.getTelegramConfig();
            if (telegramConfig == null || !telegramConfig.isEnabled()
                    || StringUtils.isEmpty(telegramConfig.getBotToken())
                    || StringUtils.isEmpty(telegramConfig.getChatId())) {
                log.warn("Telegram配置无效，无法启动机器人");
                return false;
            }
            telegramBotConfig.restartBot();
            isBotRegistered = telegramBotConfig.getBotSession() != null;
            currentRetryCount = 0;
            return isBotRegistered;
        } catch (Exception e) {
            log.error("注册Telegram机器人失败: {}", e.getMessage());
            isBotRegistered = false;
            return false;
        }
    }

    /**
     * 计划重试
     */
    private void scheduleRetry() {
        new Thread(() -> {
            try {
                Thread.sleep(retryIntervalMs);
                log.info("开始第{}次重试注册Telegram机器人", currentRetryCount + 1);
                startBot();
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
                log.warn("重试被中断");
            }
        }).start();
    }

    @Override
    public void afterPropertiesSet() throws Exception {
        DefaultBotOptions defaultBotOptions = telegramBotConfig.botOptions();
        telegramBot = new TelegramBotCus(defaultBotOptions);
        telegramBot.setApplicationContext(applicationContext);
    }
}
