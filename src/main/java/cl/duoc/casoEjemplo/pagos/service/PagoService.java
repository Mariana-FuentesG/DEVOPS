package cl.duoc.casoEjemplo.pagos.service;

import java.util.List;
import java.util.Optional;
import org.springframework.stereotype.Service;
import cl.duoc.casoEjemplo.pagos.model.Pago;
import cl.duoc.casoEjemplo.pagos.repository.PagoRepository;

@Service
public class PagoService {

    private final PagoRepository repository;

    public PagoService(PagoRepository repository) {
        this.repository = repository;
    }

    public List<Pago> findAll() {
        return repository.findAll();
    }

    public Optional<Pago> findById(Long id) {
        return repository.findById(id);
    }

    public Pago create(Pago recurso) {
        return repository.save(recurso);
    }

    public Optional<Pago> update(Long id, Pago datos) {
        return repository.findById(id).map((Pago existente) -> {
            existente.setNombre(datos.getNombre());
            existente.setOrden(datos.getOrden());
            existente.setMonto(datos.getMonto());
            existente.setEstado(datos.getEstado());
            return repository.save(existente);
        });
    }

    public boolean delete(Long id) {
        return repository.findById(id).map((Pago existente) -> {
            repository.delete(existente);
            return true;
        }).orElse(false);
    }

    // DEMO IE6 (calidad): funcionalidad nueva SIN pruebas unitarias.
    // Baja la cobertura JaCoCo bajo el 100% exigido y el pipeline debe detenerse.
    public java.math.BigDecimal totalPorEstado(String estado) {
        return repository.findAll().stream()
                .filter(p -> estado.equalsIgnoreCase(p.getEstado()))
                .map(Pago::getMonto)
                .reduce(java.math.BigDecimal.ZERO, java.math.BigDecimal::add);
    }
}
