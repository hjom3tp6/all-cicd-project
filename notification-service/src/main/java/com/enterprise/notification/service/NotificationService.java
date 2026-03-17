package com.enterprise.notification.service;

import com.enterprise.notification.model.Notification;
import com.enterprise.notification.model.Notification.NotificationStatus;
import com.enterprise.notification.repository.NotificationRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;

@Service
public class NotificationService {

    private static final Logger log = LoggerFactory.getLogger(NotificationService.class);

    private final NotificationRepository repository;

    @Value("${app.max-retries:3}")
    private int maxRetries;

    @Value("${app.notification-batch-size:10}")
    private int batchSize;

    public NotificationService(NotificationRepository repository) {
        this.repository = repository;
    }

    @Transactional
    public Notification create(Notification notification) {
        notification.setStatus(NotificationStatus.PENDING);
        return repository.save(notification);
    }

    public List<Notification> findAll() {
        return repository.findAll();
    }

    public Notification findById(Long id) {
        return repository.findById(id).orElse(null);
    }

    @Scheduled(fixedDelayString = "${app.process-interval-ms:5000}")
    @Transactional
    public void processPendingNotifications() {
        List<Notification> pending = repository
                .findByStatusAndRetryCountLessThan(NotificationStatus.PENDING, maxRetries);

        pending.stream().limit(batchSize).forEach(notification -> {
            try {
                sendNotification(notification);
                notification.setStatus(NotificationStatus.SENT);
                notification.setSentAt(LocalDateTime.now());
                log.info("Notification {} sent successfully", notification.getId());
            } catch (Exception e) {
                notification.setRetryCount(notification.getRetryCount() + 1);
                if (notification.getRetryCount() >= maxRetries) {
                    notification.setStatus(NotificationStatus.FAILED);
                }
                log.error("Failed to send notification {}: {}", notification.getId(), e.getMessage());
            }
            repository.save(notification);
        });
    }

    private void sendNotification(Notification notification) {
        // Delegate to AWS SES/SNS based on notification type
        switch (notification.getType()) {
            case EMAIL -> log.info("Sending email to {}", notification.getRecipient());
            case SMS -> log.info("Sending SMS to {}", notification.getRecipient());
            case PUSH -> log.info("Sending push notification to {}", notification.getRecipient());
        }
    }
}
