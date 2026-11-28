package cl.duoc.casoEjemplo.pagos.dto;

import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.validation.constraints.NotBlank;
import java.math.BigDecimal;
import cl.duoc.casoEjemplo.pagos.model.Pago;

@JsonIgnoreProperties(ignoreUnknown = true)
public record PagoRequest(
        @NotBlank(message = "El nombre es obligatorio") String nombre,
        String orden,
        BigDecimal monto,
        String estado) {

    public Pago toEntity() {
        Pago pago = new Pago();
        pago.setNombre(nombre);
        pago.setOrden(orden);
        pago.setMonto(monto);
        pago.setEstado(estado);
        return pago;
    }
}
