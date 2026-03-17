package com.enterprise.notification.repository;

import com.enterprise.notification.model.Notification;
import com.enterprise.notification.model.Notification.NotificationStatus;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface NotificationRepository extends JpaRepository<Notification, Long> {

    List<Notification> findByStatus(NotificationStatus status);

    List<Notification> findByStatusAndRetryCountLessThan(
            NotificationStatus status, int maxRetries);
}
